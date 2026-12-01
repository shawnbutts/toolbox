-- XP math: rates, rolling window, time to level, sample handling, formatting.
local H = require("harness")

return function(t)
  local function XP() H.boot(); return Toolbox.XP end

  t.test("new session gains nothing", function()
    local X = XP()
    local s = X.NewSession(0, 1000, 500, "A")
    t.eq(X.Gained(s, "a"), 0)
    t.eq(X.Gained(s, "p"), 0)
    t.ok(X.IsValid(s))
  end)

  t.test("gained is current total minus baseline", function()
    local X = XP()
    local s = X.NewSession(0, 1000, 500, "A")
    X.Record(s, 30, 1600, 700)
    t.eq(X.Gained(s, "a"), 600)
    t.eq(X.Gained(s, "p"), 200)
  end)

  t.test("per-hour rate", function()
    local X = XP()
    t.near(X.PerHour(1000, 1800), 2000)
    t.near(X.PerHour(50, 3600), 50)
    t.eq(X.PerHour(1000, 0), 0, "no time elapsed")
    t.eq(X.PerHour(1000, 0.5), 0, "under the minimum span")
  end)

  t.test("session rate uses the whole session", function()
    local X = XP()
    local s = X.NewSession(100, 0, 0, "A")
    X.Record(s, 200, 3000, 0)
    t.near(X.SessionRate(s, "a", 100 + 1800), 6000)   -- 3000 in half an hour
    t.eq(X.SessionRate(s, "p", 1900), 0)
  end)

  t.test("window rate equals session rate while the session is young", function()
    local X = XP()
    local s = X.NewSession(0, 0, 0, "A")
    X.Record(s, 60, 500, 0)
    X.Record(s, 240, 1200, 0)
    t.near(X.WindowRate(s, "a", 300), X.SessionRate(s, "a", 300))
    t.near(X.WindowRate(s, "a", 300), 1200 * 12)
  end)

  t.test("window rate forgets gains older than 10 minutes", function()
    local X = XP()
    local s = X.NewSession(0, 0, 0, "A")
    for sec = 10, 600, 10 do X.Record(s, sec, sec * 10, 0) end   -- 100 XP/s... 6000 in 10 min
    t.near(X.WindowRate(s, "a", 600), 6000 * 6)
    -- nothing more for 10 minutes
    for sec = 610, 1200, 10 do X.Record(s, sec, 6000, 0) end
    t.near(X.WindowRate(s, "a", 1200), 0)
    t.near(X.SessionRate(s, "a", 1200), 6000 * 3)
  end)

  t.test("window rate over a partially stale window", function()
    local X = XP()
    local s = X.NewSession(0, 0, 0, "A")
    X.Record(s, 100, 1000, 0)     -- before the window
    X.Record(s, 900, 1600, 0)     -- inside it
    -- window = [300, 900]: value at 300 is 1000, now 1600 -> 600 in 600 s
    t.near(X.WindowRate(s, "a", 900), 3600)
  end)

  t.test("samples closer than the bucket are merged", function()
    local X = XP()
    local s = X.NewSession(0, 0, 0, "A")
    X.Record(s, 20, 10, 0)
    X.Record(s, 21, 20, 0)
    X.Record(s, 25, 30, 0)
    t.eq(#s.samples, 2)
    t.eq(X.Current(s).a, 30)
    t.eq(X.Current(s).t, 20)
    X.Record(s, 31, 40, 0)
    t.eq(#s.samples, 3)
  end)

  t.test("a reading below the current total is ignored", function()
    local X = XP()
    local s = X.NewSession(0, 1000, 500, "A")
    X.Record(s, 20, 1500, 600)
    t.no(X.Record(s, 30, 0, 0), "bad read")
    t.eq(X.Gained(s, "a"), 500)
    t.eq(X.Gained(s, "p"), 100)
  end)

  t.test("unchanged readings add no samples", function()
    local X = XP()
    local s = X.NewSession(0, 1000, 500, "A")
    for sec = 1, 100 do t.no(X.Record(s, sec, 1000, 500)) end
    t.eq(#s.samples, 1)
  end)

  t.test("pruning keeps one anchor and bounds memory", function()
    local X = XP()
    local s = X.NewSession(0, 0, 0, "A")
    for sec = 1, 36000 do X.Record(s, sec, sec, 0) end    -- 10 hours of steady gains
    t.ok(#s.samples <= X.KEEP / X.BUCKET + 2, "samples: " .. #s.samples)
    t.ok(s.samples[1].t <= 36000 - X.KEEP, "anchor is at or before the oldest window start")
    t.ok(s.samples[1].t > 36000 - X.KEEP - X.BUCKET - 1, "nothing older than needed")
    t.near(X.WindowRate(s, "a", 36000), 3600, 3600 * 0.02)
    t.eq(X.Gained(s, "a"), 36000)
  end)

  t.test("next level: estimate", function()
    local X = XP()
    local p = { level = 10, intoLevel = 2000, forLevel = 10000, percent = 0.2 }
    local status, remaining, seconds = X.NextLevel(p, 8000)
    t.eq(status, "eta")
    t.eq(remaining, 8000)
    t.near(seconds, 3600)                        -- 8000 left at 8000/h
    t.near(select(3, X.NextLevel(p, 16000)), 1800)
    status = X.NextLevel({ intoLevel = 0, forLevel = 1000, percent = 0 }, 1000)
    seconds = select(3, X.NextLevel({ intoLevel = 0, forLevel = 1000, percent = 0 }, 1000))
    t.eq(status, "eta", "start of a level is not the cap")
    t.near(seconds, 3600)
  end)

  t.test("next level: no rate still reports XP needed", function()
    local X = XP()
    local p = { level = 10, intoLevel = 2000, forLevel = 10000, percent = 0.2 }
    local status, remaining, seconds = X.NextLevel(p, 0)
    t.eq(status, "norate")
    t.eq(remaining, 8000)
    t.eq(seconds, nil)
  end)

  t.test("next level: cap and unusable data", function()
    local X = XP()
    t.eq(X.NextLevel({ intoLevel = 500, forLevel = 1000, percent = 0 }, 100), "cap")
    t.eq(X.NextLevel(nil, 100), "unknown", "no data")
    t.eq(X.NextLevel({}, 100), "unknown", "empty side")
    t.eq(X.NextLevel({ intoLevel = 0, forLevel = 0, percent = 0 }, 100), "unknown", "no span")
    t.eq(X.NextLevel({ intoLevel = 1200, forLevel = 1000, percent = 0.9 }, 100), "unknown", "nothing left")
  end)

  t.test("saved session validation", function()
    local X = XP()
    t.ok(X.IsValid(X.NewSession(5, 1, 2, "A")))
    t.no(X.IsValid(nil))
    t.no(X.IsValid({}))
    t.no(X.IsValid({ v = 1, player = "A", start = 0, clock = 0, base = { a = 0 },
                     samples = { { t = 0, a = 0, p = 0 } } }), "missing base.p")
    local s = X.NewSession(5, 1, 2, "A")
    s.samples = {}
    t.no(X.IsValid(s), "no samples")
    s = X.NewSession(5, 1, 2, "A")
    s.samples[2] = { t = 1, a = 1, p = 2 }
    t.no(X.IsValid(s), "samples out of order")
    s = X.NewSession(5, 1, 2, "A")
    s.v = 99
    t.no(X.IsValid(s), "future format")
  end)

  t.test("number and duration formatting", function()
    H.boot()
    t.eq(Toolbox.FormatNumber(0), "0")
    t.eq(Toolbox.FormatNumber(999), "999")
    t.eq(Toolbox.FormatNumber(1000), "1,000")
    t.eq(Toolbox.FormatNumber(1234567.6), "1,234,568")
    t.eq(Toolbox.FormatNumber(-45000), "-45,000")
    t.eq(Toolbox.FormatDuration(7), "7s")
    t.eq(Toolbox.FormatDuration(65), "1m 05s")
    t.eq(Toolbox.FormatDuration(3723), "1h 02m 03s")
    t.eq(Toolbox.FormatDuration(-5), "0s")
    t.eq(Toolbox.FormatDuration(360000), "100h 00m 00s")
  end)

  t.test("a lower total is ignored as a bad read until it holds, then counted as no gain", function()
    H.boot()
    local X = Toolbox.XP
    local s = X.NewSession(0, 1000, 500, "Tester")
    t.no(X.Record(s, 20, 0, 0), "a 0 while a scene loads")
    t.no(X.Record(s, 21, 900, 500), "lower: not believed yet")
    t.eq(X.Current(s).a, 1000)
    X.Record(s, 23, 900, 500)
    t.ok(X.Record(s, 27, 900, 500), "held for DROP_CONFIRM seconds: a real loss")
    t.eq(X.Current(s).a, 1000, "carries on from here, the loss isn't negative gain")
    t.eq(s.offset.a, 100)
    X.Record(s, 60, 950, 500)
    t.eq(X.Gained(s, "a"), 50, "gains after the loss count")
    t.eq(X.LastHour(s, "a", 60), 50)
  end)

  t.test("the tracks are separate: producer gains count while adventurer reads lower", function()
    H.boot()
    local X = Toolbox.XP
    local s = X.NewSession(0, 1000, 500, "Tester")
    X.Record(s, 20, 900, 600)
    t.eq(X.Current(s).p, 600, "producer gain recorded at once")
    t.eq(X.Current(s).a, 1000, "adventurer held back until the drop is believed")
    t.eq(X.Gained(s, "p"), 100)
  end)

  t.test("in game: after a death the session keeps counting (reported: last hour stuck at +0)", function()
    H.boot()
    H.advance(2)
    H.S.char.adv = H.S.char.adv - 943678          -- XP lost
    H.advance(Toolbox.XP.DROP_CONFIRM + 2)
    H.gain(5000, 2000)
    H.advance(Toolbox.XP.BUCKET + 1)
    local s = Toolbox.session
    t.eq(Toolbox.XP.LastHour(s, "a", Toolbox.Now()), 5000)
    t.eq(Toolbox.XP.LastHour(s, "p", Toolbox.Now()), 2000)
    H.clearLogs()
    H.chat("/tbx xp debug")
    t.ok(H.logged("^XP lost this session %(not counted against gains%): adventurer 943,678, producer 0%.$"))
    H.reload()
    t.eq(Toolbox.session.offset.a, 943678, "the loss is remembered across a reload")
  end)

  t.test("net option: a loss inside the window is subtracted, and drops out after an hour", function()
    H.boot()
    local X = Toolbox.XP
    local s = X.NewSession(0, 1000000, 500, "Tester")
    X.Record(s, 100, 1100000, 500)               -- +100k
    X.Record(s, 200, 990000, 500)                -- -110k (a death)...
    X.Record(s, 206, 990000, 500)                -- ...believed once it holds
    t.eq(X.LastHour(s, "a", 300), 100000, "gains only (the default)")
    t.eq(X.LastHour(s, "a", 300, true), -10000, "net: +100k -110k")
    t.eq(X.Gained(s, "a", true), -10000)
    t.ok(X.SessionRate(s, "a", 300, true) < 0)
    t.eq(X.Signed(-10000), "-10,000")
    t.eq(X.Signed(100000), "+100,000")
    X.Record(s, 3000, 1000000, 500)              -- +10k later
    t.eq(X.LastHour(s, "a", 3000 + 3600 - 300, true), 10000, "the gain and the loss an hour ago have dropped out")
  end)

  t.test("net option: the setting changes the XP windows and today's XP", function()
    H.boot()
    H.chat("/tbx xp")
    H.chat("/tbx xpdetailed")
    H.chat("/tbx daily")
    H.gain(100000, 0)
    H.advance(Toolbox.XP.BUCKET + 1)
    H.S.char.adv = H.S.char.adv - 110000
    H.advance(Toolbox.XP.DROP_CONFIRM + 2)
    t.eq(H.compactText("a_hour"), "+100,000", "gains only by default")
    t.eq(H.dailyText("adv"), "100,000")
    H.chat("/tbx config")
    H.change("toolbox_config", "xp_net", true)
    t.eq(H.saved("window").net, true)
    t.eq(H.compactText("a_hour"), "-10,000")
    t.ok(H.text("a_gain"):find("^Net %-10,000  %-"), H.text("a_gain"))
    t.eq(H.dailyText("adv"), "-10,000")
    H.reload()
    t.eq(Toolbox.Window.GetNet(), true, "kept")
  end)

  t.test("Series: XP gained per slice of the last hour; before the session is false", function()
    H.boot()
    local X = Toolbox.XP
    local s = X.NewSession(1000, 0, 0, "Tester")
    X.Record(s, 1030, 100, 0)
    X.Record(s, 1250, 400, 0)
    X.Record(s, 1250 + 20, 500, 0)                   -- later in the same 2-minute slice
    local series = X.Series(s, "a", 1320, 30, 3600, false)
    t.eq(#series, 30)
    t.eq(series[1], false, "before the session")
    local total = 0
    for _, g in ipairs(series) do total = total + (g or 0) end
    t.eq(total, 500, "every gain lands in some slice")
    t.eq(series[30], 400, "slice 1200-1320: 100 -> 500")
    t.eq(series[29], 0, "slice 1080-1200: nothing")
    t.eq(series[28], 100, "slice 960-1080: the session started at 1000, +100 at 1030")
  end)

  t.test("XP Detailed shows the last hour as columns under each track", function()
    H.boot()
    H.chat("/tbx xpdetailed")
    H.advance(200)
    H.gain(3000, 0)
    H.advance(190)                                       -- the next 3-minute slice
    H.gain(1000, 500)
    H.advance(2)
    local chart = H.window():Find("a_chart")
    local W = Toolbox.Window
    local shown, tallest = 0, 0
    for _, col in ipairs(chart.children) do
      if col.style.backgroundColor ~= W.CHART_EMPTY then
        shown, tallest = shown + 1, math.max(tallest, col.style.height)
        t.eq(col.style.marginTop + col.style.height, W.CHART_H, "stands on the baseline")
      end
    end
    t.eq(#chart.children, W.CHART_COLS, "one element per column; empty ones keep their place")
    t.eq(shown, 2, "two slices with XP")
    t.eq(tallest, Toolbox.Window.CHART_H, "the busiest fills the chart")
    t.ok(H.text("a_chart_note"):find("^Last hour, 3%-min columns; best 60,000/h$"), H.text("a_chart_note"))
    local pshown = 0
    for _, col in ipairs(H.window():Find("p_chart").children) do
      if col.style.backgroundColor ~= W.CHART_EMPTY then pshown = pshown + 1 end
    end
    t.eq(pshown, 1, "producer has its own chart")
  end)
  t.test("spent: earned less the pool's growth, from the pool's first reading; losses out of the pool", function()
    local X = Toolbox.XP
    local s = X.NewSession(0, 1000, 500, "A")
    t.eq(X.Spent(s, "a", 300, 0), nil, "no reading yet")
    X.Record(s, 20, 1400, 500)                      -- 400 earned before the pools were read (an older session)
    t.ok(X.NotePool(s, 20, 300, 50))
    t.no(X.NotePool(s, 30, 999, 999), "kept: the first reading only")
    X.Record(s, 3620, 2400, 600)                    -- 1,000 more earned, the pool only 200 up
    local spent, span = X.Spent(s, "a", 500, 3620)
    t.eq(spent, 800)
    t.eq(span, 3600)
    t.eq(X.Spent(s, "p", 150, 3620), 0, "paused: the pool kept it all")
    t.eq(X.Spent(s, "a", 2000, 3620), 0, "a pool that grew past what was earned: never below 0")
    -- a death: 600 lost, out of the pool
    X.Record(s, 3700, 1800, 600)
    X.Record(s, 3700 + X.DROP_CONFIRM, 1800, 600)
    t.eq(X.Lost(s, "a"), 600)
    t.eq(X.Spent(s, "a", 500 - 600, 3710), 800, "the loss isn't spending")
    t.no(X.NotePool({ v = 1 }, 0, -1, 0), "a reading below 0 is no reading")
    -- a saved session with a broken reading loses only the reading
    local saved = X.NewSession(0, 10, 10, "A")
    saved.pool = { t = 0, a = "x" }
    t.ok(X.IsValid(saved))
    t.eq(saved.pool, nil)
  end)

  t.test("XP Detailed: what skills spent, its rate and the pool's move; xp debug prints the pools", function()
    H.boot()
    H.chat("/tbx xpdetailed")
    H.advance(1)
    t.eq(H.text("a_spent"), "Spent 0  0/h  (pool +0, +0/h)")
    H.gain(4000, 0)
    H.S.char.advPool = H.S.char.advPool - 3000      -- skills trained with 3,000 of it
    H.advance(1799)                                 -- the reading came a second after the start
    t.eq(H.text("a_spent"), "Spent 3,000  6,000/h  (pool +1,000, +2,000/h)", H.text("a_spent"))
    t.eq(H.text("p_spent"), "Spent 0  0/h  (pool +0, +0/h)")
    H.chat("/tbx xp debug")
    t.ok(H.logged("Spent since: adventurer 3,000, producer 0"))
    t.ok(Toolbox.session.pool, "the reading is part of the session")
    H.reload()
    H.advance(1)
    t.eq(Toolbox.session.pool.a, 25000, "kept across a reload")
  end)

  -- Review 82: a session saved before the pools were read showed the spending since as the session's.
  t.test("XP Detailed: a session saved before spent was tracked says when it counts from", function()
    H.boot()
    H.chat("/tbx xpdetailed")
    H.advance(1)
    t.ok(not H.text("a_spent"):find("since", 1, true), "a new session counts from its start: " .. H.text("a_spent"))
    H.advance(600)
    Toolbox.session.pool = nil                       -- as saved by an older Toolbox
    Toolbox.SaveSession(true)
    H.reload()
    H.advance(1)
    t.ok(Toolbox.session.pool, "read at once")
    t.ok(H.text("a_spent"):find("^Spent 0 since %d%d:%d%d  0/h"), H.text("a_spent"))
    H.S.noClock = true
    Toolbox.session.pool.at = ""
    H.advance(1)
    t.ok(H.text("a_spent"):find("^Spent 0 %(part of the session%)"), H.text("a_spent"))
  end)
  -- Review 83: the pools and level progress were read once a view a second, the progress again for the pools.
  t.test("the pools and level progress are read once a game time, whichever XP views are open", function()
    H.boot()
    H.advance(2)
    local function count(seconds)
      H.S.xpCalls = {}
      H.advance(seconds)
      local c = H.S.xpCalls
      return c.progress or 0, c.advPool or 0, c.prodPool or 0
    end
    local base, a = count(4)
    t.eq(a, 0, "neither view: the pools aren't read")
    t.ok(base <= 4, "the tick's progress: once a second, " .. base)
    H.chat("/tbx xp")
    local pr, pa, pp = count(4)
    t.eq(pr, base, "XP: no progress read of its own")
    t.ok(pa <= 4 and pp <= 4, "XP: each pool once a second, " .. pa .. "/" .. pp)
    H.chat("/tbx xpdetailed")
    pr, pa, pp = count(4)
    t.eq(pr, base, "XP and XP Detailed: the tick's progress serves both")
    t.ok(pa <= 4 and pp <= 4, "both views: each pool once a second, " .. pa .. "/" .. pp)
    t.ok(H.window():Find("a_spent").visible ~= false)
  end)
end
