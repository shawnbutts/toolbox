-- Slash command registration and dispatch.
local H = require("harness")

return function(t)
  t.test("both commands are registered from ShroudOnStart", function()
    H.boot()
    t.ok(H.S.commands.toolbox, "/toolbox")
    t.ok(H.S.commands.tbx, "/tbx")
    t.eq(H.S.commands.toolbox, H.S.commands.tbx, "one dispatcher")
  end)

  t.test("constructors raise at file top level (harness enforces it)", function()
    H.boot()
    t.raises(function() Shroud.Command{ name = "x", help = "x", run = print } end, "outside a callback")
    t.raises(function() Shroud.UI.Label{ text = "x" } end, "outside a callback")
  end)

  t.test("a refused registration is reported in chat", function()
    H.boot()
    H.S.taken.tbx = "taken"
    H.S.taken.toolbox = "tooCloseToChat"
    H.clearLogs()
    H.reload()
    t.ok(H.logged("/tbx: taken"), "taken reported")
    t.ok(H.logged("/toolbox: tooCloseToChat"), "tooCloseToChat reported")
  end)

  t.test("commands lists every command in chat", function()
    H.boot()
    H.clearLogs()
    H.chat("/toolbox commands")
    t.ok(H.logged("help"))
    t.ok(H.logged("/toolbox xpdetailed"))
    t.ok(H.logged("/toolbox reset"))
    t.ok(H.logged("/toolbox font"))
    t.ok(H.logged("/toolbox config"))
    t.ok(H.logged("/toolbox xp"))
    t.ok(H.logged("/toolbox spacing"))
    t.ok(H.logged("/toolbox daily"))
    t.ok(H.logged("/tbx"), "mentions the alias")
  end)

  t.test("no arguments opens the settings window; help lists commands", function()
    H.boot()
    H.clearLogs()
    H.chat("/tbx")
    t.ok(H.config() and H.config():IsShown(), "settings opened")
    t.eq(#H.logs(), 0, "no chat spam")
    H.chat("/tbx")
    t.no(H.config():IsShown(), "and closed again")
    H.chat("/tbx commands")
    t.ok(H.logged("/toolbox reset"))
    t.ok(H.logged("/toolbox help %- open the Docs window"))
    t.ok(H.logged("/toolbox commands %- list every command in chat"))
    H.chat("/tbx help")
    t.ok(H.S.windows.toolbox_docs:IsShown(), "help opens the Docs")
    H.chat("/tbx help")
    t.ok(H.S.windows.toolbox_docs:IsShown(), "and keeps it open")
  end)

  t.test("first run: a welcome line and the settings window open, once per account", function()
    H.firstBoot()
    t.ok(H.logged("Toolbox is ready: type /toolbox to open its settings"), "first run")
    t.eq(H.config(), nil, "not built in the start-up burst (the element-creation cap)")
    H.advance(Toolbox.WELCOME_DELAY)
    t.ok(H.config() and H.config():IsShown(), "the settings window opened a moment later")
    H.closeWindow("toolbox_config")
    H.clearLogs()
    H.reload()
    t.no(H.logged("Toolbox is ready"), "not again")
    t.no(H.config() and H.config():IsShown(), "and the settings stay closed")
    t.eq(H.saved("welcomed", "account"), true)
  end)

  t.test("what's new: a new version's first start opens the version window, once; a new install doesn't", function()
    H.firstBoot()
    H.advance(Toolbox.WELCOME_DELAY + 1)
    t.eq(H.saved("version_seen", "account"), Toolbox.version, "a new install notes the version")
    t.no(H.S.windows.toolbox_version and H.S.windows.toolbox_version:IsShown(), "the welcome instead")
    t.no(H.logged("the version window shows what's new"))

    H.boot({ account = { version_seen = "0.9.0" } })
    t.ok(H.logged("Toolbox is now " .. Toolbox.version .. ": the version window shows what's new"), H.lastLog())
    t.eq(H.S.windows.toolbox_version, nil, "not built in the start-up burst")
    H.advance(Toolbox.WELCOME_DELAY)
    t.ok(H.S.windows.toolbox_version:IsShown(), "opened a moment later")
    t.eq(H.saved("version_seen", "account"), Toolbox.version)
    H.closeWindow("toolbox_version")
    H.clearLogs()
    H.reload()
    H.advance(Toolbox.WELCOME_DELAY + 1)
    t.no(H.logged("what's new"), "not again")
    t.no(H.S.windows.toolbox_version and H.S.windows.toolbox_version:IsShown())

    H.boot({ account = { version_seen = false } })     -- from before 1.8.0 (no version noted)
    H.advance(Toolbox.WELCOME_DELAY)
    t.ok(H.S.windows.toolbox_version:IsShown(), "an upgrade from 1.7.0 too")
  end)

  t.test("perf: a steady low frame rate reads as a frame-rate limit, without perf quiet's advice", function()
    H.boot()
    H.advance(3, 0.04)
    H.chat("/tbx perf 10")
    t.ok(H.logged("Measuring hitches for 10 s"), H.lastLog())
    H.clearLogs()
    H.advance(10.2, 0.04)                              -- 25 a second, every frame alike: a cap
    t.ok(H.logged("^No hitches while it measured"), table.concat(H.logs(), " | "))
    t.ok(H.logged("^Your game held a steady 25 frames a second, as with a frame%-rate limit"), H.lastLog())
    t.ok(H.logged("Its timers' own work took %d+ ms of the 10 s"), H.lastLog())
    t.no(H.logged("perf quiet"), "no quiet comparison: it can't raise a capped rate")
  end)

  t.test("perf: slow frames counted, and whether Toolbox worked near them; stop ends it early", function()
    H.boot()
    H.advance(3, 0.05)                                 -- whole seconds: the tick and more ran in that frame
    H.chat("/tbx perf 10")
    t.ok(H.logged("Measuring hitches for 10 s"), H.lastLog())
    t.ok(Toolbox.PerfRunning())
    H.S.nextDelta = 0.2                                -- the frame at 103.0 (Toolbox's tick) took 200 ms
    H.advance(0.05, 0.05)
    local timers = H.S.periodics                       -- a few frames with nothing of Toolbox's
    H.S.periodics = { toolbox_perf = timers.toolbox_perf }
    H.advance(0.05, 0.05)
    H.S.nextDelta = 0.3                                -- one took 300 ms
    H.advance(0.05, 0.05)
    H.S.nextDelta = 0.06
    H.advance(0.05, 0.05)
    H.S.periodics = timers
    H.clearLogs()
    H.advance(10, 0.05)
    t.no(Toolbox.PerfRunning(), "done after 10 s")
    t.ok(H.logged("^Toolbox perf, 10 s: 2[0-9][0-9] samples %(20 a second, about one a frame below 100 frames a "
      .. "second%); 3 frames took over 50 ms %(2 over 100 ms%), the longest 300 ms%.$"), H.logs()[1])
    t.ok(H.logged("Toolbox was working near %d+%% of all samples, and near 1 of the 3 hitches %(.*toolbox_tick"),
      H.lastLog())
    t.ok(H.logged("^Your game ran at about 20 frames a second on average, so its frames were long"), H.lastLog())
    t.ok(H.logged("Its timers' own work took %d+ ms of the 10 s %([%d.]+%%%)"), H.lastLog())
    t.ok(H.logged("perf quiet: if the frame rate rises"), H.lastLog())
    t.no(H.S.periodics.toolbox_perf, "its timer is gone")

    H.chat("/tbx perf 60")
    H.advance(1, 0.05)
    H.chat("/tbx perf quiet")
    t.ok(H.logged("^Already measuring %(%d+ s left%): wait for its report"), H.lastLog())
    t.ok(H.S.periodics.toolbox_tick, "the first run goes on, timers not paused")
    H.clearLogs()
    H.chat("/tbx perf stop")
    t.ok(H.logged("^Toolbox perf, 1 s: "), H.lastLog())
    t.ok(H.logged("No hitches while it measured"))
    H.chat("/tbx perf stop")
    t.ok(H.logged("Not measuring"))
    H.chat("/tbx perf soon")
    t.ok(H.logged("Usage: /toolbox perf"))
  end)

  t.test("the half-second periodics each run in their own frame, off the tick's; the tick's work in three", function()
    H.boot()
    H.advance(2, 0.01)
    local beats, seen = {}, 0
    for name, p in pairs(H.S.periodics) do
      if p.repeating and p.period == 0.5 then
        local beat = math.floor((p.due % 0.5) * 100 + 0.5) % 50
        t.no(beats[beat], name .. " shares a frame with " .. tostring(beats[beat]))
        t.ok(beat >= 5 and beat <= 45, name .. " is off the tick's beat: " .. beat)
        beats[beat] = name
        seen = seen + 1
      end
    end
    t.ok(seen >= 5, seen .. " half-second periodics")
    local tick = H.S.periodics.toolbox_tick.due % 1
    for _, name in ipairs({ "toolbox_track", "toolbox_views" }) do       -- the tick's work, in three frames
      local off = math.abs(H.S.periodics[name].due % 1 - tick)
      t.ok(off >= 0.04 and off <= 0.96, name .. " runs apart from the tick")
    end
  end)

  t.test("perf quiet: Toolbox's timers paused while it measures, and back after", function()
    H.boot()
    H.advance(3, 0.05)
    local before = {}
    for name, p in pairs(H.S.periodics) do if p.repeating then before[#before + 1] = name end end
    t.ok(#before >= 8, #before .. " repeating timers")
    H.chat("/tbx perf quiet 10")
    t.ok(H.logged("Measuring hitches for 10 s with Toolbox's timers paused"), H.lastLog())
    for _, name in ipairs(before) do t.no(H.S.periodics[name], name .. " paused") end
    t.ok(H.S.periodics.toolbox_perf, "the sampler runs")
    H.S.nextDelta = 0.2
    H.advance(0.1, 0.05)
    H.clearLogs()
    H.advance(10, 0.05)
    t.ok(H.logged("^Toolbox's %d+ timers were paused while it measured"), H.logs()[2])
    t.ok(H.logged("1 frame took over 50 ms"), H.logs()[1])
    for _, name in ipairs(before) do t.ok(H.S.periodics[name], name .. " runs again") end
    H.gain(1000, 0)
    H.advance(2)
    t.eq(Toolbox.XP.Current(Toolbox.session).a, H.S.char.adv, "the tick works again")
  end)

  t.test("perf times every timer and its marked parts with os.clock (owner: allowed), and says when there's none",
    function()
    H.boot()
    H.advance(3, 0.05)
    H.chat("/tbx perf 10")
    H.gain(100, 0)
    H.items({ { name = "Wyvern Meat", count = 2 } })
    H.clearLogs()
    H.advance(11, 0.05)
    local all = table.concat(H.logs(), "\n")
    t.ok(all:find("Timed %(os%.clock%), timers: toolbox_[%w_]+ [%d.]+ ms at most, [%d.]+ on average, %d+ over 16 "
      .. "ms in %d+"), all)
    t.ok(all:find("Their parts: "), all)
    t.ok(all:find("tick:XP totals") or all:find("tick:day") or all:find("tick:session"), all)
    t.no(Toolbox.PerfT(), "nothing timed after")
    local clock = os.clock
    os.clock = nil                                     -- luacheck: ignore (a sandbox without it)
    H.chat("/tbx perf 10")
    H.clearLogs()
    H.advance(11, 0.05)
    os.clock = clock                                   -- luacheck: ignore
    t.ok(H.logged("has no os%.clock"), table.concat(H.logs(), "\n"))
  end)

  t.test("perf only: every timer but the ones named is paused", function()
    H.boot()
    H.advance(3, 0.05)
    H.chat("/tbx perf only tick 10")
    t.ok(H.logged("Measuring hitches for 10 s with only toolbox_tick running"), H.lastLog())
    t.ok(H.S.periodics.toolbox_tick, "kept")
    t.no(H.S.periodics.toolbox_location or H.S.periodics.toolbox_vitals, "the others paused")
    H.clearLogs()
    H.advance(11, 0.05)
    t.ok(H.logged("^Only toolbox_tick ran %(Toolbox's other %d+ timers were paused"), H.logs()[2])
    t.ok(H.S.periodics.toolbox_vitals, "back")
    H.chat("/tbx perf only")
    t.ok(H.logged("Which timers?"), H.lastLog())
  end)

  t.test("perf quiet / only hold timers registered meanwhile (a character switch rebuilds them), till the report",
    function()
    H.boot()
    H.advance(3, 0.05)
    H.chat("/tbx perf quiet 10")
    H.S.char.name = "Alt"                              -- another character: every module starts again
    H.callback("ShroudOnSceneLoaded", H.S.scene)
    for name, p in pairs(H.S.periodics) do
      t.ok(name == "toolbox_perf" or not p.repeating, name .. " stays paused (review 47)")
    end
    H.clearLogs()
    H.advance(11, 0.05)
    t.ok(H.S.periodics.toolbox_vitals and H.S.periodics.toolbox_tick, "the rebuilt timers run after the report")
    H.gain(500, 0)
    H.advance(2)
    t.eq(Toolbox.XP.Current(Toolbox.session).a, H.S.char.adv, "Alt's tick works")

    H.chat("/tbx perf only vitals 10")
    H.S.char.name = "Tester"
    H.callback("ShroudOnSceneLoaded", H.S.scene)
    t.ok(H.S.periodics.toolbox_vitals, "the one kept runs")
    t.no(H.S.periodics.toolbox_location or H.S.periodics.toolbox_buffbar, "the rest stay paused")
    H.advance(11, 0.05)
    t.ok(H.S.periodics.toolbox_location and H.S.periodics.toolbox_buffbar, "back after the report")
  end)

  t.test("perf quiet: a timer stopped for good meanwhile (the known recipes' indexing, dropped by a switch) isn't"
    .. " started again", function()
    H.boot()
    H.S.recipes = {}
    for i = 1, 400 do
      H.S.recipes[i] = { id = i, name = "Filler " .. i, ingredients = {}, results = { { name = "Filler " .. i,
        quantity = 1 } } }
    end
    H.advance(3, 0.05)
    Toolbox.Daily.PrepareKnown()
    t.ok(H.S.periodics.toolbox_known_recipes and not Toolbox.Daily.KnownRecipes(), "indexing")
    H.chat("/tbx perf quiet 10")
    t.no(H.S.periodics.toolbox_known_recipes, "paused")
    H.S.char.name = "Alt"                              -- the planner's Init drops the indexing
    H.callback("ShroudOnSceneLoaded", H.S.scene)
    H.advance(11, 0.05)
    t.ok(H.S.periodics.toolbox_vitals, "the module timers are back")
    t.no(H.S.periodics.toolbox_known_recipes, "the dropped indexing stays stopped (review 48)")
  end)

  t.test("perf only <a timer not started yet>: it runs once it starts (the known recipes' indexing)", function()
    H.boot()
    H.S.recipes = {}
    for i = 1, 400 do
      H.S.recipes[i] = { id = i, name = "Filler " .. i, ingredients = {}, results = { { name = "Filler " .. i,
        quantity = 1 } } }
    end
    H.advance(3, 0.05)
    H.clearLogs()
    H.chat("/tbx perf only known 10")
    t.eq(H.logs()[1], "No timer matches known yet: Toolbox's others are paused, and one that starts meanwhile with"
      .. " that in its name runs (the known recipes' indexing, once the planner opens).")
    t.no(H.logged("recipe book"), "(review 76: the book's read is gone)")
    Toolbox.Daily.PrepareKnown()
    t.ok(H.S.periodics.toolbox_known_recipes, "the indexing's timer runs")
    H.advance(11, 0.05)
    t.ok(Toolbox.Daily.KnownRecipes(), "indexed")
    t.ok(H.logged("^Only toolbox_known_recipes ran"), table.concat(H.logs(), "\n"))
  end)

  t.test("perf: the low frame rate line only below PERF_LOW_RATE, and not after a quiet run", function()
    H.boot()
    H.advance(3, 0.02)
    H.chat("/tbx perf 10")
    H.S.nextDelta = 0.2
    H.advance(0.02, 0.02)
    H.clearLogs()
    H.advance(10, 0.02)
    t.ok(H.logged("^Toolbox perf, 10 s: .*%(50 a second"), table.concat(H.logs(), "\n"))
    t.no(H.logged("Your game ran at about"), "50 a second isn't low")
    H.chat("/tbx perf quiet 10")
    H.clearLogs()
    H.advance(11, 0.05)
    t.ok(H.logged("^Toolbox perf, 10 s: .*%(20 a second"), table.concat(H.logs(), "\n"))
    t.no(H.logged("Your game ran at about"), "a quiet run is the comparison itself")
  end)

  t.test("perf: the low frame rate line counts each timer's time once, not its parts again (review 65)", function()
    H.boot()
    H.advance(3, 0.05)
    local clock, fake = os.clock, 0
    os.clock = function() return fake end              -- luacheck: ignore (a clock the test moves)
    H.chat("/tbx perf 10")
    Toolbox.RegisterPeriodic("toolbox_testwork", function()
      fake = fake + 0.01
      local t0 = Toolbox.PerfT()
      fake = fake + 0.005
      Toolbox.PerfAdd("nested work", t0)
    end, 1, true)
    H.clearLogs()
    H.advance(11, 0.05)
    os.clock = clock                                   -- luacheck: ignore
    Toolbox.RemovePeriodic("toolbox_testwork")
    local all = table.concat(H.logs(), "\n")
    local runs = tonumber(all:match("toolbox_testwork 15%.0 ms at most, 15%.0 on average, 0 over 16 ms in (%d+)"))
    t.ok(runs and runs >= 9, all)
    t.ok(all:find("Their parts: [^\n]*nested work 5%.0 ms at most"), "a part, not a timer: " .. all)
    t.no(all:find("timers: [^\n]*nested work"), all)
    t.ok(all:find("Its timers' own work took " .. (runs or 0) * 15 .. " ms of the 10 s", 1, true), all)
  end)

  t.test("perf: a client refusing the 0.01 s timer gets a longer one; refusing every one is said", function()
    H.boot()
    H.S.periodMin = 0.011
    H.chat("/tbx perf 10")
    t.ok(H.logged("Measuring hitches for 10 s"), H.lastLog())
    t.eq(H.S.periodics.toolbox_perf.period, Toolbox.PERF_PERIODS[2])
    H.advance(11, 0.05)
    t.ok(H.logged("about one a frame below 80 frames a second"), H.logs()[#H.logs() - 1])
    H.S.periodMin = 1
    H.clearLogs()
    H.chat("/tbx perf 10")
    t.ok(H.logged("^The game refused the measuring timer %(every period from 0%.01 to 0%.05 s, with %d+ of "
      .. "Toolbox's timers running%)"), H.lastLog())
    t.no(Toolbox.PerfRunning())
  end)

  t.test("perf: work in a frame the sampler skipped (200 frames a second) and a price answer count (review 46)",
    function()
    H.boot()
    H.advance(3, 0.005)                                -- 200 frames a second: the 0.01 s sampler skips every other
    H.chat("/tbx perf 10")
    H.advance(0.115, 0.005)                            -- off every periodic's beat
    H.gain(10, 0)                                      -- Toolbox's XP callback in this frame...
    H.advance(0.2, 0.2)                                -- ...which took 200 ms
    H.advance(0.5, 0.005)
    H.callback("ShroudOnHttpResponse", 99, true, 200, "{}", nil)
    H.advance(0.3, 0.3)
    H.advance(0.5, 0.005)
    H.clearLogs()
    H.chat("/tbx perf stop")
    t.ok(H.logged("2 frames took over 50 ms %(2 over 100 ms%)"), H.logs()[1])
    t.ok(H.logged("near 2 of the 2 hitches %(.*prices.*xp"), H.lastLog())
  end)

  t.test("the settings window's Docs button opens the Docs window", function()
    H.boot()
    t.eq(H.S.windows.toolbox_docs, nil, "not built until first opened")
    H.chat("/tbx")
    H.click("toolbox_config", "docs")
    t.ok(H.S.windows.toolbox_docs:IsShown())
    H.click("toolbox_config", "docs")
    t.ok(H.S.windows.toolbox_docs:IsShown(), "the button opens (doesn't toggle it closed)")
  end)

  t.test("the Docs window: sections, and every registered command", function()
    H.boot()
    H.chat("/tbx docs")
    local docs = H.S.windows.toolbox_docs
    t.ok(docs:IsShown())
    t.eq(docs.title, "Toolbox Docs")
    local pick = docs:Find("docs_pick")
    t.eq(pick.value, "Getting started")
    t.eq(#docs:Find("docs_body").children, 1, "only the first topic is built when it opens")
    local texts, labels = {}, {}
    local biggest, biggestTopic = 0, ""
    for _, topic in ipairs(pick.choices) do
      H.call(function() pick.onChange(pick, topic) end)
      local body = docs:Find("docs_body")
      t.eq(#body.children, 1, "only the topic shown is built: " .. topic)
      local size = 0
      for _, label in ipairs(body.children[1].children) do
        texts[#texts + 1] = label.text
        labels[#labels + 1] = label
        size = size + #label.text
        t.ok(#label.text < 4096, "under the game's cut-off for one element's text: " .. topic)
      end
      if size > biggest then biggest, biggestTopic = size, topic end
    end
    -- the guide costs one topic of the add-on's 65,536 characters of on-screen text (with everything else): the
    -- longest set the peak (test_stress), so each is held to D.TOPIC_MAX (split a long one into topics)
    t.ok(biggest <= Toolbox.Docs.TOPIC_MAX, "each topic well inside the text budget: " .. biggestTopic .. " "
      .. biggest)
    local all = table.concat(texts, "\n")
    for _, heading in ipairs({ "Getting started", "XP", "Today and the Loot Tracker", "Buff bar",
                               "Buff alerts and sounds", "Buff block", "Health, focus & Vigor bars", "Combat stats",
                               "Moving the HUD strips", "Sounds" }) do
      t.ok(all:find("\n" .. heading .. "\n", 1, true) or all:find("^" .. heading .. "\n"), "section " .. heading)
    end
    local parts = #Toolbox.Docs.CommandPages()
    t.ok(parts >= 2, "the commands split into parts")
    for i = 1, parts do
      t.ok(all:find("\nCommands (" .. i .. " of " .. parts .. ")\n", 1, true), "section Commands " .. i)
    end
    for _, cmd in ipairs(Toolbox.CommandList()) do
      t.ok(all:find("/toolbox " .. cmd.name, 1, true), "command " .. cmd.name .. " is listed")
    end
    t.ok(all:find("/toolbox xpdetailed (or xpd) - ", 1, true), "aliases shown")
    t.ok(all:find("Lock HUD Positions", 1, true), "the HUD lock tip")
    for _, label in ipairs(labels) do
      t.ok(label.class == "text" or label.class == "heading", "one text colour: " .. label.text)
    end
    H.chat("/tbx docs")
    t.no(docs:IsShown(), "the command toggles it")
  end)

  t.test("/tbx xp opens the XP window; xpdetailed and xpd open XP Detailed", function()
    H.boot()
    H.chat("/tbx xp")
    t.ok(H.compact():IsShown(), "xp -> XP window")
    t.eq(H.compact().title, "XP")
    t.no(H.window():IsShown())
    H.chat("/tbx xpdetailed")
    t.ok(H.window():IsShown(), "xpdetailed -> XP Detailed")
    t.eq(H.window().title, "XP Detailed")
    H.chat("/tbx xpd")
    t.no(H.window():IsShown(), "xpd is the same command")
  end)

  t.test("help shows the xpd alias; the old compact command is gone", function()
    H.boot()
    H.clearLogs()
    H.chat("/tbx commands")
    t.ok(H.logged("/toolbox xpdetailed %(or xpd%) %- "), "alias listed")
    H.clearLogs()
    t.no(Toolbox.Dispatch("compact"))
    t.ok(H.logged("Unknown command 'compact'"))
  end)

  t.test("xpdetailed toggles its window, alias and case-insensitive", function()
    H.boot()
    t.no(H.window():IsShown(), "starts closed")
    H.chat("/toolbox xpdetailed")
    t.ok(H.window():IsShown())
    H.chat("/tbx   XPD  ")
    t.no(H.window():IsShown())
  end)

  t.test("reset starts a new session", function()
    H.boot()
    H.gain(5000, 100)
    H.advance(60)
    t.eq(Toolbox.XP.Gained(Toolbox.session, "a"), 5000)
    H.clearLogs()
    H.chat("/tbx reset")
    t.ok(H.logged("New XP session"))
    t.eq(Toolbox.XP.Gained(Toolbox.session, "a"), 0)
    t.eq(Toolbox.session.start, ShroudTime)
  end)

  t.test("unknown subcommand", function()
    H.boot()
    H.clearLogs()
    t.no(Toolbox.Dispatch("frobnicate"))
    t.ok(H.logged("Unknown command 'frobnicate'"))
  end)

  t.test("argument parsing", function()
    H.boot()
    local w, rest = Toolbox.ParseArgs("  Reset   now please ")
    t.eq(w, "reset")
    t.eq(rest, "now please")
    w, rest = Toolbox.ParseArgs(nil)
    t.eq(w, "")
    t.eq(rest, "")
  end)

  t.test("/tbx stats lists matching readable stats and counts hidden ones", function()
    H.boot()
    H.S.stats = {
      { name = "Strength", label = "Strength", value = 50 },
      { name = "HealthMax", label = "Maximum Health", value = 812.5 },
      { name = "HealthRegen", label = "Health Regeneration", value = 3 },
      { name = "SecretHealth", label = "Secret", value = 7, hidden = true },
    }
    H.clearLogs()
    H.chat("/tbx stats HEALTH")
    t.ok(H.logged("^1 HealthMax %(Maximum Health%) = 812.5$"), H.logs()[1])
    t.ok(H.logged("^2 HealthRegen %(Health Regeneration%) = 3$"))
    t.no(H.logged("Strength"), "filtered")
    t.no(H.logged("SecretHealth"), "hidden ones aren't listed")
    t.ok(H.logged("2 readable, 1 hidden from add%-ons matching 'health' %(of 4 stats%)%."), H.lastLog())
  end)

  t.test("/tbx stats caps long lists", function()
    H.boot()
    for i = 1, 60 do H.S.stats[i] = { name = "Stat" .. i, label = "Stat " .. i, value = i } end
    H.clearLogs()
    H.chat("/tbx stats")
    t.ok(H.logged("20 more; narrow it with a word"))
    t.ok(H.logged("60 readable, 0 hidden"))
  end)

  -- Commands that are gone: no guide may still offer them (the root README did for a while; review 2026-09-30).
  -- The CHANGELOG records their removal, so it isn't checked.
  local REMOVED = { "uvtest", "buffs frame" }
  t.test("removed commands appear in no guide", function()
    local root = H.PACKAGE .. "/.."
    for _, file in ipairs({ "README.md", "toolbox/README.md", "BETA.md", "INSTALL.md", "AGENTS.md",
                             "toolbox/docs.lua", "toolbox/core.lua", "toolbox/config.lua" }) do
      local f = io.open(root .. "/" .. file)
      t.ok(f, file)
      if f then
        local text = f:read("*a")
        f:close()
        for _, cmd in ipairs(REMOVED) do
          t.no(text:find(cmd, 1, true), file .. " still mentions '" .. cmd .. "'")
        end
      end
    end
    H.boot()
    H.clearLogs()
    H.chat("/tbx buffs uvtest")
    t.no(H.logged("UV test"), "and the command itself is gone")
  end)

  t.test("/tbx version shows the version, build and how many copies loaded", function()
    H.boot()
    H.clearLogs()
    H.chat("/tbx version")
    local v = Toolbox.version:gsub("%.", "%%.")
    t.ok(H.logged("^Toolbox " .. v .. ", build dev; API 25; copies loaded: 1$"), H.lastLog())
    ToolboxCopies = 2                        -- as if an old copy also loaded
    H.clearLogs()
    H.chat("/tbx version")
    t.ok(H.logged("copies loaded: 2 %(remove the extra one%)"), H.lastLog())
  end)

  t.test("/tbx version opens the version window: one version's changes at a time, built when picked", function()
    H.boot()
    H.chat("/tbx version")
    local w = H.S.windows.toolbox_version
    t.ok(w and w:IsShown(), "version window open")
    t.eq(w.title, "Toolbox " .. Toolbox.version)
    t.eq(w:Find("version_line").text, Toolbox.VersionLine())
    local pick = w:Find("version_pick")
    t.eq(pick.value, pick.choices[1], "the newest first")
    local mine = nil
    for _, title in ipairs(pick.choices) do
      if title:find("^" .. Toolbox.version:gsub("%.", "%%.") .. " ") then mine = title end
    end
    t.ok(mine, "this version is in the list")
    t.eq(#w:Find("version_body").children, 1, "only the version shown is built")
    local oldest = pick.choices[#pick.choices]              -- never the one shown first
    H.call(function() pick.onChange(pick, oldest) end)
    local body = w:Find("version_body").children
    t.eq(#body, 2, "the picked one is built")
    t.eq(body[1].visible, false, "the one before is hidden")
    local texts = {}
    for _, label in ipairs(body[2].children) do texts[#texts + 1] = label.text end
    local all = "\n" .. table.concat(texts, "\n")
    t.ok(all:find("\nAdded\n", 1, true) or all:find("\nChanged\n", 1, true), "sections")
    t.ok(all:find("\n%- "), "items")
    t.no(all:find("`", 1, true), "no markdown left")
    H.call(function() pick.onChange(pick, pick.choices[1]) end)
    t.eq(#w:Find("version_body").children, 2, "picking one again doesn't rebuild it")
    H.chat("/tbx version")
    t.ok(w:IsShown(), "running it again leaves it open")
  end)

  t.test("ChangelogVersions splits the rows per version", function()
    H.boot()
    local v = Toolbox.Docs.ChangelogVersions({ { "version", "Unreleased" }, { "section", "Added" }, { "item", "A" },
      { "version", "0.1.0" }, { "para", "First." } })
    t.eq(#v, 2)
    t.eq(v[1].title, "Unreleased (newer than " .. Toolbox.version .. ")")
    t.eq(#v[1].entries, 2)
    t.eq(v[2].title, "0.1.0")
    t.eq(v[2].entries[1][2], "First.")
    t.eq(#Toolbox.Docs.ChangelogVersions(nil), 0)
    v = Toolbox.Docs.ChangelogVersions({ { "version", "Unreleased" }, { "version", "1.0.1" }, { "para", "Fix." } })
    t.eq(#v, 1, "an empty Unreleased is left out")
    t.eq(v[1].title, "1.0.1", "the window opens on the installed version")
  end)

  t.test("a version's long notes come in parts, a section carried on by name; short ones whole", function()
    H.boot()
    local D = Toolbox.Docs
    local long = string.rep("x", math.floor(D.TOPIC_MAX / 4))
    local rows = { { "version", "2.0.0" }, { "section", "Added" } }
    for _ = 1, 5 do rows[#rows + 1] = { "item", long } end
    rows[#rows + 1] = { "section", "Fixed" }
    rows[#rows + 1] = { "item", "A fix." }
    rows[#rows + 1] = { "version", "1.9.0" }
    rows[#rows + 1] = { "para", "Short." }
    local v = D.ChangelogVersions(rows)
    t.eq(#v, 3)
    t.eq(v[1].title, "2.0.0 (1 of 2)")
    t.eq(v[2].title, "2.0.0 (2 of 2)")
    t.eq(v[2].entries[1][2], "Added (continued)", "the section carried on")
    t.eq(v[3].title, "1.9.0", "a short one whole")
    local items = 0
    for i = 1, 2 do
      local size = 0
      for _, e in ipairs(v[i].entries) do
        size = size + #e[2]
        if e[1] == "item" then items = items + 1 end
      end
      t.ok(size <= D.TOPIC_MAX, "each part inside the limit: " .. size)
    end
    t.eq(items, 6, "nothing lost")
    for _, version in ipairs(D.ChangelogVersions(Toolbox.CHANGELOG)) do
      local size = 0
      for _, e in ipairs(version.entries) do size = size + #e[2] + 2 end
      t.ok(size <= D.TOPIC_MAX + 600, "the real notes too: " .. version.title .. " " .. size)
    end
  end)

  t.test("the commands come in parts of about even size, every command once", function()
    H.boot()
    local D = Toolbox.Docs
    local pages, seen = D.CommandPages(), 0
    t.ok(#pages >= 2)
    for _, page in ipairs(pages) do
      local size = 0
      for _, line in ipairs(page) do size = size + #line end
      t.ok(size <= D.TOPIC_MAX, "a part inside the limit: " .. size)
      seen = seen + #page
    end
    t.eq(seen, #D.CommandLines() + 1, "every command, and the /tbx line")
    t.ok(pages[1][1]:find("do the same thing", 1, true), "the /tbx line first")
  end)

  t.test("the baked-in changelog starts with the newest entries", function()
    H.boot()
    local first = Toolbox.CHANGELOG[1]
    t.eq(first[1], "version")
    local seen = false
    for _, e in ipairs(Toolbox.CHANGELOG) do
      if e[1] == "version" and e[2]:find("^" .. Toolbox.version:gsub("%.", "%%.")) then seen = true end
    end
    t.ok(seen, "has an entry for " .. Toolbox.version)
  end)

  t.test("/tbx welcome shows it now; welcome reset shows it at the next load", function()
    H.boot()
    t.no(H.logged("Toolbox is ready"), "a returning player isn't welcomed")
    H.clearLogs()
    H.chat("/tbx welcome")
    t.ok(H.logged("Toolbox is ready"))
    H.advance(Toolbox.WELCOME_DELAY)
    t.ok(H.config():IsShown(), "opens the settings too")
    H.chat("/tbx welcome reset")
    t.ok(H.logged("show again at the next"))
    H.clearLogs()
    H.reload()
    t.ok(H.logged("Toolbox is ready"), "shown at the reload")
    H.clearLogs()
    H.reload()
    t.no(H.logged("Toolbox is ready"), "and only once")
  end)

  t.test("api lists which newer functions exist", function()
    H.boot()
    H.S.noApi16, H.S.noMapTitle, H.S.noBackups = true, true, true   -- an older client
    H.reload()
    ShroudGetFriends, ShroudGetGuildMembers = nil, nil
    H.clearLogs()
    H.chat("/tbx api")
    t.ok(H.logged("Lua API 25"))
    t.ok(H.logged("Buff bar %(API 16%): none present"))
    H.clearLogs()
    ShroudSetBuffBarVisible = function() end
    ShroudGetBuffBarRect = function() end
    ShroudGetGuildMotd = function() return "" end
    H.chat("/tbx api")
    t.ok(H.logged("Buff bar %(API 16%): 2 of 5 present; missing ShroudIsBuffBarVisible, ShroudCanDismissBuff"))
    t.ok(H.logged("Friends & guild %(API 18%): 1 of 3 present"))
    t.ok(H.logged("Crafting %(API 18%): all 2 present"))
    t.ok(H.logged("Recipe book %(API 37%): all 1 present"))
    t.ok(H.logged("calendar now %(API 38%): none present"), "told by the version")
    t.ok(H.logged("Saved%-file backups %(API 39%): none present"))
    t.ok(H.logged("Map title %(API 40%): none present"))
    t.ok(H.logged("Helmet %(API 42%): none present"))
    t.ok(H.logged("no nochar file %(API 43%): none present"), "told by the version")
    H.S.noMapTitle, H.S.noBackups = nil, nil
    ShroudSetBuffBarVisible, ShroudGetBuffBarRect, ShroudGetGuildMotd = nil, nil, nil
    ShroudLuaApiVersion = 38
    H.clearLogs()
    H.chat("/tbx api")
    t.ok(H.logged("calendar now %(API 38%): all 1 present"))
    t.ok(H.logged("Plain item names %(API 44%): none present"))
    ShroudLuaApiVersion = 44
    H.clearLogs()
    H.chat("/tbx api")
    t.ok(H.logged("one item's weight and value %(API 41%): all 1 present"))
    t.ok(H.logged("Plain item names %(API 44%): all 1 present"))
    t.ok(H.logged("Recipes making an item %(API 50%): none present"))
    ShroudLuaApiVersion = 25
  end)

  t.test("api tells the API 45-58 groups on a client that has them", function()
    H.apiVersion = 58
    local ok, err = pcall(function()
      H.boot()
      H.clearLogs()
      H.chat("/tbx api")
      t.ok(H.logged("Recipes making an item %(API 50%): all 2 present"), table.concat(H.logs(), " | "))
      t.ok(H.logged("owned counts, item search %(API 55%): 1 of 3 present"), "the harness has the counts only")
      t.ok(H.logged("Item kinds %(API 52%): all 1 present"), "told by the version")
      t.ok(H.logged("codes and layouts %(API 56%): all 2 present"), "the decks")
      t.ok(H.logged("Nameplates on screen %(API 57%): all 2 present"), "the nameplates")
      t.ok(H.logged("HUD lock %(API 58%): all 1 present"), "the HUD lock")
      t.ok(H.logged("Lua API 58 %(the docs described 65 "), "the docs' API")
      t.ok(H.logged("Crops %(API 59%): none present"), "newer than the client")
    end)
    H.apiVersion = nil
    if not ok then error(err, 0) end
  end)

  t.test("options (API 64): the game's settings by section, or those matching a part of the id", function()
    H.boot()
    H.chat("/tbx options")
    t.ok(H.logged("need a newer game client %(Lua API 64%)"), H.lastLog())
    H.apiVersion = 64
    local ok, err = pcall(function()
      H.boot()
      H.S.options = {
        { id = "UIOptions.ShowHints", section = "UIOptions", name = "ShowHints", type = "boolean", value = false,
          default = true },
        { id = "UIOptions.BuffStackSeconds", section = "UIOptions", name = "BuffStackSeconds", type = "number",
          value = 300, default = 600 },
        { id = "AudioOptions.Quality", section = "AudioOptions", name = "Quality", type = "choice", value = "Medium",
          default = "High", choices = { "Low", "Medium", "High" } },
      }
      H.clearLogs()
      H.chat("/tbx options")
      t.ok(H.logged("^The game's options: 3 in 2 sections%."), table.concat(H.logs(), " | "))
      t.ok(H.logged("^  UIOptions: 2$"))
      H.chat("/tbx options buff")
      t.ok(H.logged("^UIOptions%.BuffStackSeconds = 300 %(number, default 600%)$"), H.lastLog())
      H.chat("/tbx options quality")
      t.ok(H.logged('^AudioOptions%.Quality = "Medium" %(choice, default "High"%): Low, Medium, High$'), H.lastLog())
      H.chat("/tbx options nothing")
      t.ok(H.logged('No game option has "nothing"'), H.lastLog())
    end)
    H.apiVersion = nil
    if not ok then error(err, 0) end
  end)

  t.test("Trim and ParseArgs, on short and very long text", function()
    H.boot()
    t.eq(Toolbox.Trim("  a b \n"), "a b")
    t.eq(Toolbox.Trim("   "), "")
    t.eq(Toolbox.Trim(nil), "")
    t.eq(Toolbox.Trim(", 2026-09-28 ,", "%s,"), "2026-09-28")
    local long = " " .. string.rep("x ", 300)
    t.eq(#Toolbox.Trim(long), 599)
    local w, rest = Toolbox.ParseArgs("  Group  add   Tonic Water  ")
    t.eq(w, "group")
    t.eq(rest, "add   Tonic Water")
    w, rest = Toolbox.ParseArgs("XP")
    t.eq(w, "xp")
    t.eq(rest, "")
    w, rest = Toolbox.ParseArgs("")
    t.eq(w, "")
    t.eq(rest, "")
    t.raises(function() return long:match("^%s*(.-)%s*$") end, "pattern too complex")   -- the harness models it
  end)

  t.test("/tbx xp debug: recorded vs game totals, last hour, and ignored lower readings", function()
    H.boot()
    H.gain(500, 0)
    H.advance(2)
    H.clearLogs()
    H.chat("/tbx xp debug")
    t.ok(H.logged("^Session: Tester, started .* ago, %d+ samples; newest .* ago: adventurer 1,000,500, "
      .. "producer 500,000%.$"))
    t.ok(H.logged("^Game totals now: adventurer 1,000,500, producer 500,000%.$"))
    t.ok(H.logged("^Last hour: adventurer %+500, producer %+0%.$"))
    t.ok(H.logged("^Readings lower than recorded, ignored: none%.$"))
    H.S.char.adv = H.S.char.adv - 100            -- a total that went down (a death?)
    H.advance(3)
    H.clearLogs()
    H.chat("/tbx xp debug")
    t.ok(H.logged("^Readings lower than recorded, ignored: %d+; the last .* ago: adventurer 1,000,400 %(recorded "
      .. "1,000,500%)"), H.lastLog())
  end)

  t.test("every window open at once stays within the game's 8 windows", function()
    H.boot()
    for _, c in ipairs({ "/tbx xp", "/tbx xpdetailed", "/tbx daily", "/tbx dd", "/tbx config", "/tbx combat detail",
                         "/tbx notify show", "/tbx docs", "/tbx version", "/tbx docs", "/tbx version" }) do
      H.chat(c)
    end
    H.setGuild("Knights", "Raid at 8")            -- the Notifications window too
    H.advance(2)
    local n = 0
    for _ in pairs(H.S.windows) do n = n + 1 end
    t.ok(n <= 8, n .. " windows")
    t.ok(H.S.windows.toolbox_version:IsShown(), "the version window, opened last")
    t.eq(H.S.windows.toolbox_docs, nil, "Docs made way for it")
  end)

  -- result-event probe (API 18) ------------------------------------------------

  t.test("a save the game refuses is reported in chat, not every time", function()
    H.boot()
    H.S.flushFails = true
    H.clearLogs()
    H.chat("/tbx reset")                                -- saves and flushes
    H.gain(100, 0)
    H.advance(Toolbox.flushSeconds + 1)
    t.ok(H.logged("Couldn't write Toolbox's saved settings to disk"), H.lastLog())
    local warned = #H.logs()
    H.gain(100, 0)
    H.advance(Toolbox.flushSeconds + 1)
    t.eq(#H.logs(), warned, "at most every few minutes")
    t.ok((Toolbox.flushFailures or 0) >= 2, "each failure is counted")
    H.S.flushFails = nil
  end)

  t.test("/tbx api shows made and the last recipe's yield (API 24)", function()
    H.boot()
    H.S.recipes = { [7] = { id = 7, name = "Crimson Pine Binding", ingredients = {},
                            results = { { name = "Crimson Pine Binding", quantity = 4 } } } }
    H.craftResults({ { kind = "craft", recipeId = 7, recipeName = "Crimson Pine Binding", item = "Crimson Pine Binding",
                       quantity = 1, crafted = 1, exceptional = 0, failed = 0, made = 4, outcome = "success",
                       experience = 100, items = { { name = "Crimson Pine Binding", quantity = 4 } } } })
    H.clearLogs()
    H.chat("/tbx api")
    t.ok(H.logged("failed=0; made=4; outcome=success"))
    t.ok(H.logged("^    last recipe's yield: Crimson Pine Binding x4$"))
    H.S.recipes = { [7] = { id = 7, name = "Crimson Pine Binding", ingredients = {} } }
    H.craftResults({ { kind = "craft", recipeId = 7, recipeName = "Recipe: Crimson Pine Binding", item = "x",
                       quantity = 1, crafted = 1, exceptional = 0, failed = 0, outcome = "success", experience = 1 } })
    H.clearLogs()
    H.chat("/tbx api")
    t.ok(H.logged("^    last recipe's yield: no results field %(before API 24%)$"))
  end)

  t.test("/tbx api reports the result events: not yet, then counts, fields and name matching", function()
    H.boot()
    H.clearLogs()
    H.chat("/tbx api")
    t.ok(H.logged("^  ShroudOnCraftResults: not yet$"))
    t.ok(H.logged("^  ShroudOnGatherResults: not yet$"))
    t.ok(H.logged("^Vigor %(API 20%): all 1 present%.$"))
    H.clearLogs()
    H.craftResults({ { kind = "craft", recipeId = 12, recipeName = "Iron Ingot", item = "Iron Ingot", quantity = 5,
                       crafted = 5, exceptional = 1, failed = 0, outcome = "mixed", experience = 120, items = {} } })
    t.ok(H.logged("^Probe: ShroudOnCraftResults fired: kind=craft; recipeId=12;.*outcome=mixed; experience=120"),
      H.lastLog())
    H.items({ { "Iron Ingot", 5 } })
    H.craftResults({ { kind = "salvage", item = "Iron Sword", quantity = 1, crafted = 0, exceptional = 0, failed = 0,
                       outcome = "success", experience = 0, items = { { name = "Iron Ingot", quantity = 2 } } } })
    t.eq(#H.logs(), 1, "the chat line only the first time")
    H.gatherResults({ { node = "Iron Ore Node", failed = false, experience = 40,
                        items = { { name = "Iron Ore", quantity = 3 } } } }, 2)
    H.craftingState({ open = true, station = "Smelter", busy = false })
    H.clearLogs()
    H.chat("/tbx api")
    t.ok(H.logged("^  ShroudOnCraftResults: 2 times %(2 results%)"), "counted")
    t.ok(H.logged("^    last: kind=salvage.*items: Iron Ingot x2"), "salvage returns listed")
    t.ok(H.logged("^  ShroudOnGatherResults: 1 time %(1 result, 2 dropped%)"))
    t.ok(H.logged("node=Iron Ore Node; failed=false; experience=40; items: Iron Ore x3"))
    t.ok(H.logged("^  ShroudOnCraftingStateChanged: 1 time"))
    t.ok(H.logged("open=true; station=Smelter; busy=false"))
    t.ok(H.logged("^  Last items gained %(%d+s ago%): Iron Ingot x5"))
    t.ok(H.logged("^  Gathered names also seen gained: none; not seen gained %(yet%): Iron Ore$"))
    H.items({ { "Iron Ore", 3 } })                     -- looted from the node; the station is still open
    H.craftingState({ open = false, station = "", busy = false })
    H.items({ { "Wolf Pelt", 1 } })                    -- not from the station
    H.clearLogs()
    H.chat("/tbx api")
    t.ok(H.logged("^  Gathered names also seen gained: Iron Ore$"))
    t.ok(H.logged("^  Gained while a crafting window was open: Iron Ore x3$"), "only while it was open")
  end)

  t.test("the probe reads results that are game objects, and says when names differ", function()
    H.boot()
    local obj = setmetatable({}, { __index = function(_, k)
      local fields = { kind = "craft", item = "Iron Ingot (Exceptional)", crafted = 1 }
      if fields[k] == nil then error("no field " .. k) end
      return fields[k]
    end })
    H.craftResults({ obj })
    H.items({ { "Iron Ingot", 1 } })
    H.clearLogs()
    H.chat("/tbx api")
    t.ok(H.logged("first: kind=craft; item=Iron Ingot %(Exceptional%); crafted=1"), "fields read, missing ones skipped")
    t.ok(H.logged("isn't among them"), "the loot filter would need a closer look")
  end)
end

