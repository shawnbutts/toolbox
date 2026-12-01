-- Items gained today and the Loot Tracker window (pinned and hover pop-up).
local H = require("harness")

return function(t)
  local function day() return Toolbox.Daily.day end
  local D = function() return Toolbox.Daily end

  -- model -------------------------------------------------------------------

  t.test("model: items add up by name; dropped kinds are counted", function()
    H.boot()
    local d = D().New("k")
    t.ok(D().AddItems(d, { { name = "Iron Ore", quantity = 5 }, { name = "Wolf Pelt", quantity = 1 } }, 0))
    D().AddItems(d, { { name = "Iron Ore", quantity = 3 } }, 2)
    t.eq(d.items["Iron Ore"], 8)
    t.eq(d.items["Wolf Pelt"], 1)
    t.eq(d.dropped, 2)
    t.no(D().AddItems(d, { { name = "", quantity = 1 }, { name = "X", quantity = 0 }, "junk" }, 0), "ignored")
  end)

  t.test("model: kinds past the cap go to one 'other' line", function()
    H.boot()
    local d = D().New("k")
    for i = 1, D().MAX_KINDS do D().AddItems(d, { { name = "Item " .. i, quantity = 1 } }, 0) end
    D().AddItems(d, { { name = "One too many", quantity = 4 }, { name = "Item 1", quantity = 1 } }, 0)
    t.eq(d.items["One too many"], nil)
    t.eq(d.items[D().OTHER], 4)
    t.eq(d.items["Item 1"], 2, "known names still count")
  end)

  t.test("model: sorted by count, then name", function()
    H.boot()
    local d = D().New("k")
    d.items = { B = 2, A = 2, C = 9 }
    local names = D().SortedItems(d)
    t.eq(table.concat(names, ","), "C,A,B")
  end)

  t.test("model: a new day clears items; v1 saves without items still load", function()
    H.boot()
    local d = D().New("day1")
    D().AddItems(d, { { name = "Ore", quantity = 1 } }, 3)
    D().Roll(d, "day2")
    t.eq(next(d.items), nil)
    t.eq(d.dropped, 0)
    local old = { v = 1, key = "k", gold = 0, kills = 0, a = 0, p = 0, last = {} }
    t.ok(D().IsValid(old))
    D().Upgrade(old)
    t.eq(type(old.items), "table")
  end)

  -- live --------------------------------------------------------------------

  t.test("items gained are counted and survive a reload", function()
    H.boot()
    H.items({ { "Iron Ore", 5 }, { "Wolf Pelt", 1 } })
    H.items({ { "Iron Ore", 2 } })
    H.advance(1)
    H.advance(Toolbox.flushSeconds)                  -- the day is stored with the flush
    H.reload()
    t.eq(day().items["Iron Ore"], 7)
    t.eq(day().items["Wolf Pelt"], 1)
  end)

  t.test("window lists items sorted by count, with totals", function()
    H.boot()
    H.items({ { "Wolf Pelt", 1 }, { "Iron Ore", 12 }, { "Arrows", 40 } })
    H.goldChange(250)
    H.combat({ { kind = "death", fromYou = true } })
    H.advance(1)
    H.chat("/tbx dailydetailed")
    t.ok(H.detail():IsShown())
    t.eq(H.detail().title, "Loot Tracker")
    local rows = H.detailRows()
    t.eq(#rows, 3)
    t.eq(rows[1][1], "Arrows")
    t.eq(rows[1][2], "40")
    t.eq(rows[3][1], "Wolf Pelt")
    t.eq(H.detail():Find("summary").text, "Gold 250  |  Kills 1")
    t.eq(H.detail():Find("items_summary").text, "Items looted: 53 (3 kinds)")
    t.eq(H.detail():Find("date").text, "Today 2026-09-27")
    t.eq(H.detail():Find("more").visible, false)
  end)

  t.test("new items are appended, counts update, and nothing is rebuilt each tick", function()
    H.boot()
    H.items({ { "Iron Ore", 1 } })
    H.chat("/tbx dd")
    H.advance(1)
    local created = H.S.created or 0
    H.advance(30)
    t.eq(H.S.created or 0, created, "no elements created while nothing new arrives")
    H.items({ { "Iron Ore", 4 }, { "Gem", 1 } })
    H.advance(1)
    local rows = H.detailRows()
    t.eq(#rows, 2)
    t.eq(rows[1][1], "Iron Ore")
    t.eq(rows[1][2], "5")
    t.eq(rows[2][1], "Gem", "appended")
    t.eq((H.S.created or 0) - created, 1, "one new row")
  end)

  t.test("rows get re-sorted when shown, at most every RESORT_SECONDS", function()
    H.boot()
    H.chat("/tbx dd")
    H.items({ { "A", 1 } })
    H.advance(1)
    H.items({ { "B", 2 } })
    H.advance(1)
    t.eq(H.detailRows()[1][1], "A", "appended in arrival order while open")
    H.chat("/tbx dd")                                   -- close
    H.advance(Toolbox.DailyDetail.RESORT_SECONDS)
    H.chat("/tbx dd")                                   -- reopen: out of order, so rebuilt
    t.eq(H.detailRows()[1][1], "B")
    H.items({ { "A", 5 } })                             -- A overtakes B
    H.chat("/tbx dd")
    H.chat("/tbx dd")                                   -- reopened too soon: left alone
    t.eq(H.detailRows()[1][1], "B")
    H.chat("/tbx dd")
    H.advance(Toolbox.DailyDetail.RESORT_SECONDS)
    H.chat("/tbx dd")
    t.eq(H.detailRows()[1][1], "A", "re-sorted once allowed")
  end)

  t.test("a rebuild stays well inside the element burst", function()
    H.boot()
    local list = {}
    for i = 1, 200 do list[#list + 1] = { string.format("Item %03d", i), i } end
    H.items(list)
    H.advance(Toolbox.DailyDetail.RESORT_SECONDS)
    local before = H.S.created or 0
    H.chat("/tbx dd")
    local made = (H.S.created or 0) - before
    t.ok(made <= Toolbox.DailyDetail.MAX_ROWS, "rows added: " .. made)
    t.ok(3 * Toolbox.DailyDetail.MAX_ROWS < 500, "3 elements per row, under the 500 burst")
    t.eq(H.detailRows()[1][1], "Item 200", "highest count first")
  end)

  t.test("no items yet", function()
    H.boot()
    H.chat("/tbx dd")
    t.eq(H.detail():Find("items_summary").text, "No items looted yet")
    t.eq(#H.detailRows(), 0)
  end)

  t.test("rows are capped; the rest and dropped kinds are summarised", function()
    H.boot()
    local list = {}
    for i = 1, Toolbox.DailyDetail.MAX_ROWS + 5 do list[#list + 1] = { string.format("Item %03d", i), 1 } end
    H.items(list, 3)
    H.chat("/tbx dd")
    t.eq(#H.detailRows(), Toolbox.DailyDetail.MAX_ROWS)
    t.eq(H.detail():Find("more").text, "+5 more kinds not listed; +3 kinds the game didn't itemise")
    t.eq(H.detail():Find("more").visible, true)
  end)

  t.test("midnight clears the list", function()
    H.boot()
    H.items({ { "Iron Ore", 1 } })
    H.chat("/tbx dd")
    H.advance(1)
    H.S.date = "2026-09-28"
    H.advance(1)
    t.eq(#H.detailRows(), 0)
    H.items({ { "Gem", 2 } })
    H.advance(1)
    t.eq(H.detailRows()[1][1], "Gem")
  end)

  t.test("text size and spacing reach the item rows", function()
    H.boot()
    H.items({ { "Iron Ore", 1 } })
    H.chat("/tbx dd")
    H.chat("/tbx font 16")
    local row = H.detail():Find("list").children[1]
    t.eq(row.children[1].style.fontSize, 16)
    t.eq(row.children[2].style.height, Toolbox.Window.LineHeight())
  end)

  -- hover and pinning -------------------------------------------------------

  t.test("hovering Today pops up Loot Tracker after the delay", function()
    H.boot()
    H.chat("/tbx daily")
    H.hover("toolbox_daily", nil, true)
    H.advance(Toolbox.Hover.SHOW_DELAY - 0.2, 0.1)
    t.no(H.detail():IsShown())
    H.advance(0.3, 0.1)
    t.ok(H.detail():IsShown())
    t.eq(H.saved("daily_detail") and H.saved("daily_detail").open or false, false, "pop-up not remembered")
    H.hover("toolbox_daily", nil, false)
    H.hover("toolbox_daily_detail", "body", true)       -- move into it: stays
    H.advance(2, 0.1)
    t.ok(H.detail():IsShown())
    H.hover("toolbox_daily_detail", "body", false)
    H.advance(1, 0.1)
    t.no(H.detail():IsShown(), "closes after leaving both")
  end)

  t.test("the two hover pop-ups are independent", function()
    H.boot()
    H.chat("/tbx daily")
    H.chat("/tbx xp")
    H.hover("toolbox_daily", nil, true)
    H.advance(1, 0.1)
    t.ok(H.detail():IsShown())
    t.no(H.window():IsShown(), "XP Detailed not affected")
  end)

  t.test("pinned Loot Tracker stays and is remembered; dd pins a pop-up", function()
    H.boot()
    H.chat("/tbx daily")
    H.hover("toolbox_daily", nil, true)
    H.advance(1, 0.1)
    H.chat("/tbx dd")
    t.eq(H.saved("daily_detail").open, true)
    H.hover("toolbox_daily", nil, false)
    H.advance(2, 0.1)
    t.ok(H.detail():IsShown(), "pinned")
    H.reload()
    t.ok(H.detail():IsShown(), "reopened after reload")
  end)

  t.test("settings: show and hover checkboxes for Loot Tracker", function()
    H.boot()
    H.chat("/tbx daily")
    H.chat("/tbx config")
    t.eq(H.config():Find("hover_daily").value, true, "hover on by default")
    H.change("toolbox_config", "hover_daily", false)
    H.hover("toolbox_daily", nil, true)
    H.advance(2, 0.1)
    t.no(H.detail():IsShown())
    t.eq(H.saved("daily_window").hover, false)
    H.change("toolbox_config", "show_daily_detail", true)
    t.ok(H.detail():IsShown())
    H.closeWindow("toolbox_daily_detail")
    t.eq(H.config():Find("show_daily_detail").value, false)
  end)

  t.test("help lists loot and its aliases, the older dailydetailed and dd", function()
    H.boot()
    H.clearLogs()
    H.chat("/tbx commands")
    t.ok(H.logged("/toolbox loot %(or dailydetailed, dd%)"), H.logs()[1])
  end)

  -- Reset (owner, 2026-10-04): a run counted from a moment, the day kept underneath.
  local function names()
    local out = {}
    for _, r in ipairs(H.detailRows()) do out[#out + 1] = r[1] .. "=" .. r[2] end
    return table.concat(out, ", ")
  end

  t.test("Reset: the Loot Tracker counts from now; the Today window keeps the whole day", function()
    H.boot()
    H.chat("/tbx loot")
    H.items({ { "Iron Ore", 5 }, { "Wolf Pelt", 2 } })
    H.goldChange(100)
    H.advance(2)
    t.eq(names(), "Iron Ore=5, Wolf Pelt=2")
    H.click("toolbox_daily_detail", "dd_reset")
    t.eq(names(), "", "nothing since the reset")
    t.ok(H.detail():Find("date").text:find("^Since %d%d:%d%d %(<1m%)$"), H.detail():Find("date").text)
    t.ok(H.detail():Find("dd_today").visible ~= false, "Show all of today offered")
    H.items({ { "Iron Ore", 3 }, { "Bone", 1 } })
    H.goldChange(40)
    H.advance(2)
    t.eq(names(), "Iron Ore=3, Bone=1", "only this run")
    t.eq(H.detail():Find("summary").text, "Gold 40  |  Kills 0")
    t.eq(day().items["Iron Ore"], 8, "the day keeps everything")
    t.eq(day().gold, 140)
    H.chat("/tbx daily")
    t.eq(H.dailyText("gold"), "140", "the Today window: the whole day")
  end)

  t.test("Show all of today undoes it; a run survives a reload and ends at midnight", function()
    H.boot()
    H.chat("/tbx loot")
    H.items({ { "Iron Ore", 5 } })
    H.advance(1)
    H.chat("/tbx loot reset")
    H.items({ { "Bone", 2 } })
    H.advance(1)
    H.advance(Toolbox.flushSeconds)                  -- the day is stored with the flush
    H.reload()                                     -- (it reopens: it was open)
    H.advance(1)
    t.eq(names(), "Bone=2", "still the run after a reload")
    H.click("toolbox_daily_detail", "dd_today")
    t.eq(names(), "Iron Ore=5, Bone=2", "all of today again")
    t.eq(H.detail():Find("dd_today").visible, false)
    H.chat("/tbx loot reset")
    H.S.date = "2026-09-28"
    H.advance(2)
    t.eq(day().since, nil, "a new day: no run")
    t.ok(H.detail():Find("date").text:find("^Today"), H.detail():Find("date").text)
  end)

  t.test("Reset covers the Crafted and Gathered views too", function()
    H.boot()
    H.chat("/tbx loot")
    H.gatherResults({ { node = "Iron Vein", failed = false, experience = 5,
                        items = { { name = "Iron Ore", quantity = 4 } } } })
    H.items({ { "Iron Ore", 4 } })
    H.advance(1)
    H.chat("/tbx loot view gathered")
    t.eq(names(), "Iron Ore=4")
    H.chat("/tbx loot reset")
    t.eq(names(), "")
    H.gatherResults({ { node = "Iron Vein", failed = false, experience = 5,
                        items = { { name = "Iron Ore", quantity = 2 } } } })
    H.items({ { "Iron Ore", 2 } })
    H.advance(1)
    t.eq(names(), "Iron Ore=2")
  end)

  -- Run rates (owner, 2026-10-04): per hour of play since the reset.
  t.test("a run's rates: per hour of play, after its first minute; the header shows how long", function()
    H.boot()
    H.chat("/tbx loot")
    H.chat("/tbx loot reset")
    H.goldChange(500)
    H.advance(30)
    t.eq(H.detail():Find("summary").text, "Gold 500  |  Kills 0", "no rate in the first minute")
    H.advance(30 * 60 - 30 + 2)                          -- half an hour of play (rates move once a minute)
    t.eq(H.detail():Find("summary").text, "Gold 500 (1,000/h)  |  Kills 0 (0/h)")
    t.ok(H.detail():Find("date").text:find("%(30m%)$"), H.detail():Find("date").text)
    t.ok(H.detail():Find("summary").tooltip:find("over 30m of play"), H.detail():Find("summary").tooltip)
  end)

  t.test("a run's play time pauses while logged out and through a reload, and carries on", function()
    H.boot()
    H.chat("/tbx loot")
    H.chat("/tbx loot reset")
    H.advance(10 * 60)
    H.callback("ShroudOnDisableScript")                  -- /lua reload as the game does it: saved at shutdown
    H.reload()                                           -- (the window reopens: it was open)
    H.S.time = ShroudTime + 3600                         -- an hour away before the next tick
    ShroudTime = H.S.time
    H.advance(5 * 60 + 3)
    t.ok(math.abs(Toolbox.Daily.RunPlayed() - 15 * 60) <= 3, "15 minutes of play: " .. Toolbox.Daily.RunPlayed())
    t.ok(H.detail():Find("date").text:find("%(15m%)$"), H.detail():Find("date").text)
  end)

  t.test("model: durations and per-hour", function()
    H.boot()
    t.eq(D().Duration(30), "<1m")
    t.eq(D().Duration(47 * 60), "47m")
    t.eq(D().Duration(72 * 60 + 5), "1h 12m")
    t.eq(D().PerHour(100, 59), nil)
    t.eq(D().PerHour(100, 1800), 200)
  end)

  -- Run history (owner, 2026-10-07): runs filed as they end, to compare farming spots.
  local function runRows()
    local out = {}
    for _, r in ipairs(H.detailRows()) do out[#out + 1] = r[1] .. " = " .. r[2] end
    return out
  end

  t.test("runs: filed at the next Reset with their place, length and rates; listed newest first", function()
    H.boot()
    H.chat("/tbx loot")
    H.chat("/tbx loot reset")
    H.S.scene = "Northern Lowlands"
    H.callback("ShroudOnSceneLoaded", H.S.scene)   -- a scene change: the game says so
    H.goldChange(600)
    H.items({ { "Iron Ore", 10 } })
    H.advance(30 * 60 + 2)                               -- half an hour
    H.chat("/tbx loot reset")                            -- files it, starts the next
    H.S.scene = "Highvale"
    H.callback("ShroudOnSceneLoaded", H.S.scene)   -- a scene change: the game says so
    H.goldChange(100)
    H.advance(10 * 60 + 2)
    H.chat("/tbx loot reset")
    H.chat("/tbx loot view runs")
    local rows = runRows()
    t.eq(#rows, 2, table.concat(rows, " | "))
    t.ok(rows[1]:find("^%d%d:%d%d Highvale %(10m%) = [56]%d%dg/h$"), rows[1])          -- about 600 gold an hour
    t.ok(rows[2]:find("^%d%d:%d%d Northern Lowlands %(30m%) = 1,[12]%d%dg/h$"), rows[2]) -- about 1,200
    local tip = H.detail():Find("list").children[2].children[1].tooltip
    t.ok(tip:find("Gold 600 %(1,[12]%d%d/h%), kills 0"), tip)
    t.ok(tip:find("10 items %(1 kinds%)"), tip)
    t.eq(H.detail():Find("items_summary").text, "Last 2 runs, newest first")
  end)

  t.test("by kind (API 52): the Looted view's line, every kind in its tooltip, kept by a reload and runs",
    function()
    H.boot()
    H.chat("/tbx loot")
    H.chat("/tbx loot reset")
    H.items({ { "Iron Ore", 30, { itemType = "material" } }, { "Black Pearl", 12, { itemType = "reagent" } },
              { "Mandrake Root", 10, { itemType = "reagent" } }, { "Plate Helm", 1, { itemType = "armor" } },
              { "Rusty Nail", 2 } })                     -- no kind (an older client): left out
    H.advance(2)
    local note = H.detail():Find("view_note")
    t.ok(note.text:find("^By kind: 30 materials, 22 reagents, 1 armor%."), note.text)
    t.ok(note.tooltip:find("By kind: 30 materials, 22 reagents, 1 armor"), note.tooltip)
    for i = 1, 4 do H.items({ { "Thing " .. i, 1, { itemType = ({ "tool", "food", "book", "potion" })[i] } } }) end
    H.advance(2)
    t.ok(note.text:find("22 reagents, 1 armor, 1 book, %+3 more%."), note.text)
    t.ok(note.tooltip:find("1 tool"), "every kind in the tooltip: " .. note.tooltip)
    H.advance(Toolbox.flushSeconds)                      -- the day is stored with the flush
    H.reload()
    H.chat("/tbx loot")
    H.advance(2)
    t.ok(H.detail():Find("view_note").text:find("^By kind: 30 materials"), "kept")
    H.advance(60)
    H.chat("/tbx loot reset")                            -- files the run with its kinds
    H.chat("/tbx loot view runs")
    local tip = H.detail():Find("list").children[1].children[1].tooltip
    t.ok(tip:find("By kind: 30 materials, 22 reagents"), tip)
    t.eq(H.saved("loot_runs").list[1].byKind.reagent ~= nil, true)
    t.eq(Toolbox.Daily.KindsText({}), nil)
  end)

  t.test("runs: Show all of today and midnight file a run; under a minute isn't kept; at most 10; per character",
      function()
    H.boot()
    H.chat("/tbx loot")
    H.chat("/tbx loot reset")
    H.advance(30)
    H.chat("/tbx loot today")
    t.eq(#Toolbox.Daily.Runs(), 0, "30 s: not kept")
    H.chat("/tbx loot reset")
    H.advance(120)
    H.chat("/tbx loot today")
    t.eq(#Toolbox.Daily.Runs(), 1, "filed by Show all of today")
    H.chat("/tbx loot reset")
    H.advance(120)
    H.S.date = "2026-09-28"
    H.advance(2)
    t.eq(#Toolbox.Daily.Runs(), 2, "filed at midnight")
    for _ = 1, 12 do
      H.chat("/tbx loot reset")
      H.advance(61)
    end
    t.eq(#Toolbox.Daily.Runs(), Toolbox.Daily.RUNS_KEEP)
    H.restart(nil, true)
    t.eq(#Toolbox.Daily.Runs(), Toolbox.Daily.RUNS_KEEP, "kept across a restart")
    H.logout()
    H.S.char.name = "Alt"
    H.callback("ShroudOnSceneLoaded", "Novia")
    t.eq(#Toolbox.Daily.Runs(), 0, "Alt's own history")
  end)

  t.test("runs: where a run was played most is kept; Compass points to it, only in that scene", function()
    H.boot()
    H.chat("/tbx loot")
    H.chat("/tbx loot reset")
    H.S.scene = "Northern Lowlands"
    H.callback("ShroudOnSceneLoaded", H.S.scene)   -- a scene change: the game says so
    H.S.pos = { 1000, 20, -500 }                         -- the way there: a short stop
    H.advance(60)
    for i = 1, 30 do                                     -- the farming spot, moving about within it
      H.S.pos = { 2010 + (i % 3) * 4, 30, 3010 + (i % 5) * 2 }
      H.advance(10)
    end
    H.S.scene = "Highvale"                               -- back to town for a bit
    H.callback("ShroudOnSceneLoaded", H.S.scene)   -- a scene change: the game says so
    H.S.pos = { 5, 1, 5 }
    H.advance(30)
    H.chat("/tbx loot reset")
    local spot = Toolbox.Daily.Runs()[1].spot
    t.ok(spot, "a spot is kept")
    t.eq(spot.scene, "Northern Lowlands")
    t.eq(spot.raw, "NorthernLowlands")
    t.ok(math.abs(spot.x - 2014) < 3 and math.abs(spot.z - 3014) < 3 and spot.y == 30,
      "the middle of the farming spot: " .. spot.x .. ", " .. spot.y .. ", " .. spot.z)

    H.chat("/tbx loot view runs")
    local row = H.detail():Find("list").children[1]
    t.ok(row.children[1].tooltip:find("Played most around %(201%d[%.%d]*, 30, 301%d[%.%d]*%) in Northern Lowlands"),
      row.children[1].tooltip)
    local mark = row.children[4]
    t.eq(mark.text, "Compass")
    t.ok(mark.visible ~= false, "shown for a run with a spot")
    H.call(function() mark.onClick(mark) end)
    t.eq(H.S.beacon, nil, "not from another scene")
    t.ok(H.lastLog():find("That run was in Northern Lowlands"), H.lastLog())
    H.S.scene = "Northern Lowlands"
    H.callback("ShroudOnSceneLoaded", H.S.scene)   -- a scene change: the game says so
    H.call(function() mark.onClick(mark) end)
    t.ok(H.S.beacon and math.abs(H.S.beacon[1] - spot.x) < 1e-6 and H.S.beacon[3] == spot.z, "set at the spot")
    t.ok(H.S.beacon[4]:find("^Loot run %d%d:%d%d$"), H.S.beacon[4])
    t.ok(H.lastLog():find("Your compass points where your %d%d:%d%d run was played most: Northern Lowlands %("),
      H.lastLog())
    H.S.noMap = true
    H.call(function() mark.onClick(mark) end)
    t.ok(H.lastLog():find("didn't set the beacon"), H.lastLog())
  end)

  -- API 30: each run's spot as a marker of ours on the map, in its scene.
  local function markersHere()
    local out = {}
    for _, m in ipairs(ShroudGetMapMarkers()) do out[#out + 1] = m end
    return out
  end

  t.test("runs on the map: a flag per run in the scene you're in, set again on arrival; off removes them", function()
    H.boot()
    H.chat("/tbx loot reset")
    H.S.scene = "Northern Lowlands"
    H.callback("ShroudOnSceneLoaded", H.S.scene)   -- a scene change: the game says so
    H.S.pos = { 2000, 30, 3000 }
    H.advance(300)
    H.chat("/tbx loot reset")                            -- the first run filed, in Northern Lowlands
    H.advance(1)
    local m = markersHere()
    t.eq(#m, 1, "its marker, in the scene you're in")
    t.ok(m[1].id:find("^run%-2026%-09%-27%-%d%d%d%d$"), m[1].id)
    t.ok(m[1].label:find("^Loot run %d%d:%d%d$"), m[1].label)
    t.eq(m[1].icon, "flag")
    t.eq(math.floor(m[1].x) .. "," .. math.floor(m[1].z), "2000,3000")
    t.ok(m[1].note:find("^Started %d%d:%d%d on 2026%-09%-27, %dm\nGold 0 %(0/h%), kills 0\n0 items$"), m[1].note)
    local tip = Toolbox.DailyDetail.RunTooltip(Toolbox.Daily.Runs()[1])
    t.ok(tip:find("A flag marks it on your map there; Compass points you to it."), tip)
    -- another scene: none of its own; back again, the flag is set again (the game's are per scene)
    H.S.scene = "Highvale"
    H.callback("ShroudOnSceneLoaded", H.S.scene)   -- a scene change: the game says so
    H.S.pos = { 5, 1, 5 }
    H.advance(300)
    H.chat("/tbx loot reset")                            -- a second run, in Highvale
    H.advance(1)
    t.eq(#markersHere(), 1, "Highvale's run")
    H.S.markers = {}                                     -- a new session: the game kept none
    H.S.scene = "Northern Lowlands"
    H.callback("ShroudOnSceneLoaded", H.S.scene)   -- a scene change: the game says so
    H.advance(1)
    t.eq(#markersHere(), 1, "set again on arrival")
    local sets = H.S.markerSets
    H.advance(10)
    t.eq(H.S.markerSets, sets, "nothing set again while nothing changes")
    H.chat("/tbx config")
    H.change("toolbox_config", "dd_markers", false)
    t.eq(#markersHere(), 0, "switched off: taken down")
    t.eq(Toolbox.ReadSaved("daily_detail").markers, false)
    H.change("toolbox_config", "dd_markers", true)
    t.eq(#markersHere(), 1)
  end)

  t.test("runs on the map: a refusal is tried again later; an older client keeps the Compass only", function()
    H.boot()
    H.chat("/tbx loot reset")
    H.S.pos = { 10, 0, 10 }
    H.advance(300)
    H.S.markerRefuse = "pvp"
    H.chat("/tbx loot reset")
    H.advance(1)
    t.eq(#markersHere(), 0)
    t.eq(Toolbox.DailyDetail.markerFailed, "pvp")
    H.S.markerRefuse = nil
    H.advance(5)
    t.eq(#markersHere(), 0, "not at once")
    H.advance(Toolbox.DailyDetail.MARKER_RETRY)
    t.eq(#markersHere(), 1, "tried again")
    H.S.noMarkers = true
    H.reload()
    H.advance(1)
    local tip = Toolbox.DailyDetail.RunTooltip(Toolbox.Daily.Runs()[1])
    t.ok(tip:find("%. Compass points you to it%.$"), tip)
    H.chat("/tbx config")
    t.eq(H.config():Find("dd_markers").enabled, false, "greyed out: needs a newer client")
  end)

  t.test("runs: a run's ground squares are capped; the busiest stays", function()
    H.boot()
    H.chat("/tbx loot reset")
    H.S.pos = { 400, 0, 400 }
    H.advance(300)                                       -- the spot: 5 minutes
    for i = 1, Toolbox.Daily.SPOTS_MAX * 2 do            -- a long route afterwards, a new square each second
      H.S.pos = { i * 50, 0, -2000 }
      H.advance(1)
    end
    local n = 0
    for _ in pairs(Toolbox.Daily.day.since.spots) do n = n + 1 end
    t.eq(n, Toolbox.Daily.SPOTS_MAX)
    H.chat("/tbx loot reset")
    local spot = Toolbox.Daily.Runs()[1].spot
    t.eq(spot.x, 400)
    t.eq(spot.z, 400)
  end)

  t.test("runs: older runs without a spot, and a damaged one, get no Compass", function()
    H.boot()
    H.chat("/tbx loot reset")
    H.advance(120)
    H.chat("/tbx loot reset")
    H.advance(120)
    H.chat("/tbx loot reset")
    local list = Toolbox.Daily.Runs()
    list[1].spot = nil
    list[2].spot = { raw = "Novia", x = "1", y = 0, z = 0 }
    Toolbox.Daily.runsVersion = Toolbox.Daily.runsVersion + 1
    H.chat("/tbx loot")
    H.chat("/tbx loot view runs")
    local rows = H.detail():Find("list").children
    t.eq(rows[1].children[4].visible, false)
    t.eq(rows[2].children[4].visible, false)
    t.ok(not rows[1].children[1].tooltip:find("Played most"), rows[1].children[1].tooltip)
    t.eq(Toolbox.DailyDetail.MarkRun(1), false)
    t.ok(H.lastLog():find("That run has no spot recorded%.$"), H.lastLog())
  end)

  t.test("runs: a spot whose scene name is missing or damaged still works, unnamed (review 20)", function()
    H.boot()
    H.chat("/tbx loot reset")
    H.advance(120)
    H.chat("/tbx loot reset")
    H.advance(120)
    H.chat("/tbx loot reset")
    H.advance(120)
    H.chat("/tbx loot reset")
    local list = Toolbox.Daily.Runs()
    list[1].spot = { raw = "Novia", x = 1, y = 2, z = 3 }
    list[2].spot = { raw = "Novia", scene = 7, x = 1, y = 2, z = 3 }
    list[3].spot = { raw = "Novia", scene = "", x = 1, y = 2, z = 3 }
    Toolbox.Daily.runsVersion = Toolbox.Daily.runsVersion + 1
    H.chat("/tbx loot")
    H.chat("/tbx loot view runs")
    local rows = H.detail():Find("list").children
    for i = 1, 3 do
      local tip = rows[i].children[1].tooltip
      t.ok(tip:find("Played most around %(1, 2, 3%)%. A flag marks it"), tip)
      t.ok(rows[i].children[4].visible ~= false, "Compass shown")
      H.call(function() rows[i].children[4].onClick(rows[i].children[4]) end)
      t.ok(H.lastLog():find("Your compass points where your %d%d:%d%d run was played most: another scene %(1, 2, 3%)"),
        H.lastLog())
    end
  end)

  t.test("runs: the estimated value per hour, from the prices when the run ended", function()
    H.boot()
    H.chat("/tbx loot")
    H.chat("/tbx loot values on")
    H.chat("/tbx loot reset")
    H.items({ { "Iron Ore", 30 } })
    H.advance(2)
    H.httpRespond(#H.S.requests, true, 200, '{"items":[{"item":"Iron Ore","avg90d":5,"sold90d":10}],"missing":[]}')
    H.advance(60 * 60)                                   -- an hour
    H.chat("/tbx loot reset")
    H.chat("/tbx loot view runs")
    local row = H.detailRows()[1]
    t.ok(row[3] == "150g/h" or row[3] == "149g/h", "30 ore x 5g over an hour: " .. tostring(row[3]))
    t.eq(Toolbox.Daily.Runs()[1].value, 150, "the run's value")
  end)

  t.test("runs chart: a bar per run, oldest on the left, as tall as its rate; the best one green", function()
    H.boot()
    H.chat("/tbx loot")
    t.eq(#H.detail():Find("runs_chart").children, 0, "no bars until the Runs view shows")
    for _, gold in ipairs({ 100, 400, 200 }) do
      H.chat("/tbx loot reset")
      H.goldChange(gold)
      H.advance(10 * 60 + 2)
    end
    H.chat("/tbx loot reset")
    H.chat("/tbx loot view runs")
    local chart = H.detail():Find("runs_chart")
    t.ok(chart.visible ~= false, "shown in the Runs view")
    t.eq(#chart.children, Toolbox.Daily.RUNS_KEEP, "made once shown")
    local h = {}
    for i = 1, 3 do h[i] = chart.children[i].style.height end
    t.eq(h[2], Toolbox.DailyDetail.RUN_CHART_H, "the best run (400) is full height")
    t.ok(h[1] < h[3] and h[3] < h[2], "100 < 200 < 400: " .. table.concat(h, ", "))
    t.eq(chart.children[2].style.backgroundColor, "@green")
    t.eq(chart.children[1].style.backgroundColor, "@gold")
    t.eq(chart.children[4].style.height, 1, "an unused bar")
    t.ok(chart.children[2].tooltip:find("gold/h"), chart.children[2].tooltip)
    t.ok(H.detail():Find("runs_chart_note").text:find("^Gold per hour, oldest to newest%. Best: "),
      H.detail():Find("runs_chart_note").text)
    H.chat("/tbx loot view looted")
    t.eq(chart.visible, false, "only in the Runs view")
  end)
  t.test("runs to a file (API 51): Save runs to a file adds them to the file's history; once each", function()
    H.apiVersion = 51
    local ok, err = pcall(function()
      H.boot()
      H.chat("/tbx dd")
      H.chat("/tbx dd view runs")
      local w = H.detail()
      t.eq(w:Find("dd_export").visible, false, "no runs yet")
      H.chat("/tbx loot reset")
      H.items({ { "Iron Ore", 4 } })
      H.goldChange(25)
      H.advance(90)
      H.chat("/tbx loot reset")                     -- the run is filed, and saved to the file at once (the history)
      H.advance(2)
      t.eq(w:Find("dd_export").visible, true)
      local f = H.S.dataFiles["loot-runs-tester.json"].data
      t.eq(f.toolbox, "loot_runs")
      t.eq(#f.runs, 1)
      t.eq(f.runs[1].gold, 25)
      H.advance(11)
      H.click("toolbox_daily_detail", "dd_export")
      t.ok(H.logged("^Saved as loot%-runs%-tester%.json in Toolbox's data folder.*: 1 run in it, 0 new%."), H.lastLog())
      H.advance(11)
      H.chat("/tbx loot export")
      t.ok(H.logged(": 1 run in it, 0 new%."), "the same run isn't added twice: " .. H.lastLog())
      local old = { date = "2026-01-02", at = "10:00", scene = "Old place", played = 600, gold = 5, kills = 1 }
      H.S.dataFiles["loot-runs-tester.json"].data.runs[2] = old
      H.advance(11)
      H.chat("/tbx loot export")
      t.ok(H.logged(": 2 runs in it, 0 new%."), "runs no longer kept in the game stay in the file: " .. H.lastLog())
      t.eq(H.S.dataFiles["loot-runs-tester.json"].data.runs[2].scene, "Old place", "newest first")
    end)
    H.apiVersion = nil
    if not ok then error(err, 0) end
  end)

  t.test("run history (API 51): the Runs view lists 30 of the file's runs, with totals of them all; a refused write"
    .. " is tried again", function()
    H.apiVersion = 51
    local ok, err = pcall(function()
      H.boot()
      local runs = {}
      for i = 1, 40 do                               -- an older history in the file
        runs[i] = { date = string.format("2025-10-%02d", 41 - i > 31 and 1 or 41 - i), at = string.format("%02d:00",
          i % 24), scene = "Place " .. i, played = 3600, gold = 1000, kills = 5, items = 10, kinds = 2, nodes = 0,
          value = i <= 20 and 2000 or nil }
      end
      H.S.dataFiles["loot-runs-tester.json"] = { data = { toolbox = "loot_runs", v = 1, character = "tester",
        runs = runs }, time = 0 }
      H.chat("/tbx dd")
      H.chat("/tbx dd view runs")
      H.advance(2)
      local w = H.detail()
      t.eq(#w:Find("list").children, Toolbox.DailyDetail.MAX_ROWS, "30 rows")
      t.eq(w:Find("items_summary").text, "Last 30 of 40 runs, newest first")
      local more = w:Find("more")
      t.ok(more.visible ~= false and more.text:find("^All 40 runs since 2025%-10%-01: 40h 0m of play, gold 40,000"
        .. " %(1,000/h%), 400 items, loot value 40,000g? %(2,000g?/h over the 20 priced%)%."), more.text)
      H.S.dataRefuse = "rate"                        -- the next write refused once
      H.chat("/tbx loot reset")
      H.goldChange(50)
      H.advance(90)
      H.chat("/tbx loot reset")                      -- filed: the write is refused
      H.advance(1)
      t.eq(#H.S.dataFiles["loot-runs-tester.json"].data.runs, 40, "not written yet")
      t.eq(w:Find("items_summary").text, "Last 30 of 41 runs, newest first", "listed at once")
      H.S.dataRefuse = nil
      H.advance(Toolbox.DailyDetail.HISTORY_RETRY + 1)
      t.eq(#H.S.dataFiles["loot-runs-tester.json"].data.runs, 41, "written on the retry")
      t.eq(H.S.dataFiles["loot-runs-tester.json"].data.runs[1].gold, 50, "newest first")
    end)
    H.apiVersion = nil
    if not ok then error(err, 0) end
  end)

  t.test("run totals: one run, none priced; an older client lists the kept runs only", function()
    H.boot()
    t.eq(Toolbox.DailyDetail.TotalsText({}), "")
    local one = { date = "2026-11-01", at = "10:00", scene = "X", played = 1800, gold = 300, kills = 1, items = 4 }
    t.eq(Toolbox.DailyDetail.TotalsText({ one }), "Your run since 2026-11-01: 30m of play, gold 300 (600/h), 4 items.")
    t.eq(Toolbox.DailyDetail.RunsList(), Toolbox.Daily.Runs(), "no data files: the kept runs")
  end)
end
