-- The farming probe (Toolbox.Farm, end of daily.lua): what the game says is under the mouse, for the farmer's helper.
local H = require("harness")

return function(t)
  t.test("farm probe: prints each new reading under the mouse for its time, then stops", function()
    H.boot()
    H.chat("/tbx farm probe 20")
    t.ok(H.logged("^Farm probe: for 20 seconds"), H.lastLog())
    H.S.underMouse = { kind = "object", name = "Carrot Plant", text = "Carrot Plant\nNeeds water\n18h left", id = 12 }
    H.advance(1)
    t.ok(H.logged("^Under the mouse: object 'Carrot Plant' %(id 12%): Carrot Plant / Needs water / 18h left"
      .. " %(you at .*%)$"),
      H.lastLog())
    H.clearLogs()
    H.advance(3)
    t.no(H.logged("Under the mouse"), "the same reading isn't repeated")
    H.S.underMouse = { kind = "deco", name = "Growing plant (Royal Elderberry Plant)\nGrowth Rate x0.1\nNeeds Water",
                       text = "Growing plant (Royal Elderberry Plant)\nGrowth Rate x0.1\nNeeds Water", id = 805302915 }
    H.advance(1)                                         -- the game sends the tooltip as the name too (2026-12-01)
    t.ok(H.logged("^Under the mouse: deco 'Growing plant %(Royal Elderberry Plant%)' %(id 805302915%): Growing plant"
      .. " %(Royal Elderberry Plant%) / Growth Rate x0%.1 / Needs Water %(you at .*%)$"), H.lastLog())
    H.clearLogs()
    H.S.underMouse = { kind = "ui", name = "Backpack", text = "", id = -1 }
    H.advance(1)
    t.no(H.logged("Under the mouse"), "the UI is left out")
    H.S.underMouse = { kind = "object", name = "Garlic Plant", text = string.rep("x", 400), id = 13 }
    H.advance(1)
    t.ok(H.logged("Garlic Plant' %(id 13%): x+%.%.%. %(you at .*%)$"), "a long text cut in chat")
    H.advance(20)
    t.ok(H.logged("^Farm probe: stopped %(3 readings%)"), H.lastLog())
    t.no(Toolbox.Farm.IsProbing())
  end)

  t.test("farm probe: stop; the readings to a data file on API 51", function()
    local ok, err = pcall(function()
      H.boot()
      H.chat("/tbx farm probe")
      H.S.underMouse = { kind = "deco", name = "Planter", text = "Planter\nEmpty", id = 3 }
      H.advance(1)
      H.chat("/tbx farm probe stop")
      t.ok(H.logged("^Saved as farm%-probe%.json"), H.lastLog())
      local f = H.S.dataFiles["farm-probe.json"].data
      t.eq(f.toolbox, "farm_probe")
      t.eq(f.readings[1].text, "Planter\nEmpty")
      t.ok(f.readings[1].where ~= nil, "where you stood")
      H.chat("/tbx farm probe stop")
      t.ok(H.logged("not running"), H.lastLog())
      H.chat("/tbx farm help me")
      t.ok(H.logged("farm probe"), H.lastLog())
    end)
    if not ok then error(err, 0) end
  end)

  t.test("farm probe: seeds leaving the bags, with their class; a decoration being placed; where you stood",
    function()
    H.boot()
    H.S.inventory = { { name = "Royal Elderberry Seed", quantity = 5, itemClass = "Seed", itemType = "other" },
                      { name = "Iron Ore", quantity = 10 } }
    H.S.pos = { 100.4, 20, -50.6 }
    H.advance(1)                                         -- (the game's per-frame position)
    H.chat("/tbx farm probe")
    H.S.inventory[1].quantity = 4
    H.inventoryChanged()
    t.ok(H.logged("^Bags: Royal Elderberry Seed 5 %-> 4 %[class Seed, kind other%] at %(100, 20, %-51%)$"), H.lastLog())
    H.clearLogs()
    H.inventoryChanged()
    t.no(H.logged("^Bags:"), "nothing moved, nothing said")
    table.remove(H.S.inventory, 2)
    H.inventoryChanged()
    t.ok(H.logged("^Bags: Iron Ore 10 %-> 0 %[class none, kind none%]"), H.lastLog())
    H.callback("ShroudOnDecoPlacementStarted", { name = "Royal Elderberry Seed", key = "item:abc" })
    t.ok(H.logged("^Placing a decoration: Royal Elderberry Seed %(item:abc%) at %(100, 20, %-51%)$"), H.lastLog())
    H.S.underMouse = { kind = "deco", name = "Growing plant (X)", text = "Growing plant (X)\nNeeds Water", id = 7 }
    H.advance(1)
    t.ok(H.logged("%(you at %(100, 20, %-51%)%)$"), H.lastLog())
    H.chat("/tbx farm probe stop")
    H.clearLogs()
    H.inventoryChanged()
    t.no(H.logged("^Bags:"), "only while probing")
  end)

  -- the farm tracker -------------------------------------------------------------------

  local FA = function() return Toolbox.Farm end
  local T0 = 1800000000
  local function lot()                                   -- a player town, the clock running from T0
    H.boot()
    H.S.clock = T0                                       -- (boot starts the harness afresh)
    H.S.scene, H.S.sceneRaw, H.S.sceneInfo = "Brittany Lot", "POT_Brittany", { isPot = true }
    H.callback("ShroudOnSceneLoaded", H.S.scene)
    H.S.pos = { 120, 42, -56 }
    H.advance(1)
  end
  local function spot(planter, slot, x, fields)
    local c = { id = planter .. ":" .. slot, planter = planter, slot = slot, x = x, y = 42, z = -56, stage = "empty" }
    for k, v in pairs(fields or {}) do c[k] = v end
    return c
  end
  local function growing(planter, slot, x, name, fields)
    local f = { stage = "growing", name = name, growthRate = 1 }
    for k, v in pairs(fields or {}) do f[k] = v end
    return spot(planter, slot, x, f)
  end
  local function adopt(list)                             -- your planters' spots, made yours by Add planters near me
    H.S.crops = list
    H.chat("/tbx farm add")
  end

  t.test("farm: durations shown", function()
    t.eq(FA().Left(2 * 3600 + 10 * 60 + 30), "2h 10m")
  end)

  t.test("farm: reminders before water is due, ready to harvest, a login summary; once each", function()
    lot()
    adopt({ growing("aaaaaaaaaaaa", 1, 121, "Red Rose Bush", { watered = true, nextWaterIn = 3600 }),
            growing("aaaaaaaaaaaa", 2, 122, "Red Rose Bush", { watered = true, nextWaterIn = 3720 }),
            spot("aaaaaaaaaaaa", 3, 123, { stage = "mature", name = "Blue Rose Bush" }) })
    t.eq(#FA().Plants(), 3)
    H.advance(Toolbox.Farm.CHECK_EVERY + 1)
    local n = FA().NotesCheck(0)
    t.ok(n and n.text:find("Ready to harvest: 1 Blue Rose Bush %(Brittany Lot%)%."), n and n.text)
    local seen = n.seen
    H.S.clock = T0 + 3600 - 4 * 60                       -- 4 minutes before the first (lead 5)
    for _, c in ipairs(H.S.crops) do
      if c.nextWaterIn then c.nextWaterIn = c.nextWaterIn - (3600 - 4 * 60) end
    end
    H.advance(Toolbox.Farm.CHECK_EVERY + 1)
    n = FA().NotesCheck(seen)
    t.ok(n and n.text:find("^Water in 4m: 1 Red Rose Bush %(Brittany Lot%)%.$"), n and n.text)
    seen = n.seen
    H.advance(Toolbox.Farm.CHECK_EVERY + 1)
    t.eq(FA().NotesCheck(seen), nil, "told once")
    H.advance(Toolbox.Farm.SAVE_EVERY + 1)
    H.restart(nil, true)
    H.S.clock = T0 + 5 * 3600                            -- logged out past both
    H.advance(Toolbox.Farm.CHECK_EVERY + 1)
    n = FA().NotesCheck(0)
    t.ok(n and n.text:find("^2 plants need water, 1 is ready to harvest %(Brittany Lot%)%.$"), n and n.text)
  end)

  t.test("farm: the Farm window lists places and plants, Compass and Forget (twice); the menu opens it", function()
    lot()
    adopt({ growing("aaaaaaaaaaaa", 1, 121, "Red Rose Bush", { needsWater = true, nextWaterIn = 0 }),
            growing("aaaaaaaaaaaa", 2, 122, "Red Rose Bush", { watered = true, nextWaterIn = 3 * 3600 }),
            growing("bbbbbbbbbbbb", 1, 124, "Carrot", { watered = true, nextWaterIn = 5400 }) })
    H.chat("/tbx farm")
    local w = H.S.windows.toolbox_farm
    t.ok(w and w.visible ~= false, "open")
    local function row(i)
      local r = w:Find("fa_row_" .. i)
      if not r or r.visible == false then return nil end
      return r.children[1].text .. " | " .. r.children[2].text .. " | " .. r.children[3].text
    end
    t.eq(row(1), "Brittany Lot |  | Compass")
    t.eq(row(2), "Red Rose Bush x2 | 1 need water, water in 3h 0m | Forget")
    t.eq(row(3), "Carrot | water in 1h 30m | Forget")
    t.eq(row(4), nil)
    t.ok(w:Find("fa_next").text:find("^Next: Red Rose Bush x2"), w:Find("fa_next").text)
    H.call(function() w:Find("fa_row_1").children[3].onClick() end)
    t.ok(H.S.beacon ~= nil, "Compass: the beacon there")
    H.call(function() w:Find("fa_row_3").children[3].onClick() end)
    t.eq(w:Find("fa_row_3").children[3].text, "Sure?")
    H.call(function() w:Find("fa_row_3").children[3].onClick() end)
    t.ok(H.logged("^Farm: forgot 1 Carrot%.$"), H.lastLog())
    t.eq(row(3), nil)
    H.chat("/tbx farm list")
    t.ok(H.logged("^  Red Rose Bush x2: "), H.lastLog())
    H.chat("/tbx farm")
    t.no(FA().IsShown(), "closed again")
  end)

  t.test("farm: only in a player town or a scene with your plants; off reads nothing; no clock, no tracker", function()
    H.boot()
    H.S.clock = T0
    H.S.pos = { 120, 42, -56 }
    H.S.crops = { growing("aaaaaaaaaaaa", 1, 121, "Red Rose Bush") }
    H.advance(3 * Toolbox.Farm.CROPS_EVERY)
    t.eq(H.S.cropReads, nil, "an adventure area isn't read")
    lot()
    H.chat("/tbx farm off")
    H.S.cropReads = nil
    H.advance(3 * Toolbox.Farm.CROPS_EVERY)
    t.eq(H.S.cropReads, nil, "off")
    H.chat("/tbx farm on")
    H.advance(Toolbox.Farm.CROPS_EVERY + 1)
    t.ok((H.S.cropReads or 0) > 0, "read in a player town")
    H.boot()
    H.S.noClock = true
    t.eq(FA().Has(), false)
    H.chat("/tbx farm list")
    t.ok(H.logged("needs the computer's clock"), H.lastLog())
    H.S.noClock = nil
  end)

  -- the crop reading -------------------------------------------------------------------------

  local function read() H.advance(Toolbox.Farm.CROPS_EVERY + 1) end

  t.test("farm: a crop you plant or water near you makes its planter yours; a neighbor's isn't followed",
    function()
    lot()
    local mine1, mine2 = spot("aaaaaaaaaaaa", 1, 122), spot("aaaaaaaaaaaa", 2, 123)
    local theirs = spot("bbbbbbbbbbbb", 1, 150, { stage = "growing", name = "Carrot", needsWater = true,
                                                   nextWaterIn = 0, growthRate = 1 })
    H.S.crops = { mine1, mine2, theirs }
    read()
    t.eq(#FA().Plants(), 0, "nothing yours yet")
    t.eq(H.S.cropRadius, Toolbox.Farm.NEAR, "only near you until a planter is yours")
    mine1.stage, mine1.name, mine1.needsWater, mine1.nextWaterIn, mine1.matureIn, mine1.growthRate =
      "sprout", "Red Rose Bush", true, 0, 86400, 1
    read()
    t.ok(H.logged("^Farm: planted Red Rose Bush %(Brittany Lot%)%.$"), H.lastLog())
    t.eq(#FA().Plants(), 1)
    local r = FA().Plants()[1]
    t.eq(r.spots, "aaaaaaaaaaaa:1")
    t.eq(r.n, 1)
    t.eq(r.water, "needs")
    t.eq(r.x, 122, "the spot's own place")
    H.advance(Toolbox.Farm.CHECK_EVERY + 1)
    t.eq(FA().NotesCheck(0), nil, "no reminder for the first watering: you're there")
    mine1.needsWater, mine1.watered, mine1.nextWaterIn = false, true, 7 * 3600
    read()
    r = FA().Plants()[1]
    t.eq(r.water, "watered")
    t.eq(r.due, T0 + 7 * 3600)
    t.eq(r.ripe, T0 + 86400)
    t.eq(H.S.cropRadius, 2 + Toolbox.Farm.CROPS_MARGIN, "out to your farthest crop between full readings")
    local fulls = 0
    for _ = 1, Toolbox.Farm.CROPS_FULL_EVERY do
      local before = H.S.cropReads
      H.advance(1)
      if H.S.cropReads ~= before and H.S.cropRadius == Toolbox.Farm.CROPS_RADIUS then fulls = fulls + 1 end
    end
    t.eq(fulls, 1, "the whole radius once a minute")
    t.eq(#FA().Plants(), 1, "the neighbor's carrot isn't yours")
    theirs.needsWater, theirs.watered = false, true          -- watered 30 m off: not by you
    read()
    t.eq(#FA().Plants(), 1, "watering far off adopts nothing")
    mine2.stage, mine2.name, mine2.watered, mine2.nextWaterIn = "growing", "Garlic", true, 3600
    read()
    t.eq(#FA().Plants(), 2, "another spot of your planter")
    H.chat("/tbx farm list")
    t.ok(H.logged("^  Red Rose Bush: water in 7h 0m$"), table.concat(H.logs(), " | "))
    mine1.needsWater, mine1.watered, mine1.nextWaterIn = false, true, nil
    read()
    H.chat("/tbx farm list")
    t.ok(H.logged("^  Red Rose Bush: ready in 1d 0h$"), H.lastLog())
    for k in pairs(mine1) do
      if k ~= "id" and k ~= "planter" and k ~= "slot" and k ~= "x" and k ~= "y" and k ~= "z" then mine1[k] = nil end
    end
    mine1.stage = "empty"
    read()
    t.eq(#FA().Plants(), 1, "harvested: gone")
    H.advance(Toolbox.Farm.SAVE_EVERY + 1)
    local saved = H.saved("farm", "account")
    t.eq(saved and saved.v, 2)
    t.eq(saved.planters.POT_Brittany, "aaaaaaaaaaaa 122 42 -56", "the planter saved, with its place")
    H.chat("/tbx farm")
    t.eq(H.S.windows.toolbox_farm:Find("fa_add"):IsVisible(), true, "Add planters near me")
  end)

  t.test("farm: Add planters near me; Forget; a planter picked up", function()
    lot()
    local rose = spot("cccccccccccc", 1, 125, { stage = "growing", name = "Red Rose Bush", watered = true,
                                                 nextWaterIn = 3600, growthRate = 1 })
    local carrot = spot("dddddddddddd", 1, 128, { stage = "mature", name = "Carrot", growthRate = 1 })
    local far = spot("eeeeeeeeeeee", 1, 170, { stage = "mature", name = "Onion", growthRate = 1 })
    H.S.crops = { rose, carrot, far }
    H.chat("/tbx farm add")
    t.ok(H.logged("^Farm: added 2 planters near you%.$"), H.lastLog())
    local plants = function() return FA().Plants() end
    t.eq(#plants(), 2, "the rose and the carrot; the onion 50 m off isn't")
    H.chat("/tbx farm add")
    t.ok(H.logged("^Farm: no new planter within 10 m of you%.$"), H.lastLog())
    H.chat("/tbx farm forget carrot")
    t.ok(H.logged("^Farm: forgot 1 carrot%.$"), table.concat(H.logs(), " | "))
    read()
    t.eq(#plants(), 1, "its planter given up: it doesn't come back")
    t.eq(FA().PlanterCount(), 1)
    H.S.crops = { carrot, far }                       -- the rose's planter picked up, you 5 m from it
    read()
    t.eq(#plants(), 0, "gone while in range")
    t.eq(FA().PlanterCount(), 0)
  end)

  t.test("farm: the reading's radius and how often (the load in a busy town)", function()
    local F = Toolbox.Farm
    local planters = { a = { x = 30, y = 0, z = 0 }, b = { x = 10, y = 0, z = 0 }, c = {} }
    t.eq(F.CropRadius(planters, 0, 0, 0, false, false, false), F.NEAR, "nothing of yours: near you only")
    t.eq(F.CropRadius(planters, 0, 0, 0, false, false, true), F.ADD_NEAR, "Add planters near me")
    t.eq(F.CropRadius(planters, 0, 0, 0, true, true, false), F.CROPS_RADIUS, "a full reading")
    t.eq(F.CropRadius(planters, 0, 0, 0, true, false, false), 30 + F.CROPS_MARGIN, "the farthest planter here")
    t.eq(F.CropRadius(planters, -40, 0, 0, true, false, false), F.CROPS_RADIUS, "at most the full radius")
    t.eq(F.CropRadius({ c = {} }, 0, 0, 0, true, false, false), F.CROPS_RADIUS, "places not known: a full reading")
    lot()
    H.S.crops = {}
    H.advance(2 * F.CROPS_EVERY)
    local before = H.S.cropReads or 0
    H.advance(10 * F.CROPS_EVERY)
    t.eq((H.S.cropReads or 0) - before, 10, "one reading every " .. F.CROPS_EVERY .. " s")
    -- a crop of yours whose rate wobbles and whose times tick down: nothing to save
    local c = spot("dddddddddddd", 1, 121, { stage = "growing", name = "Carrot", watered = true, nextWaterIn = 3600,
                                              matureIn = 80000, growthRate = 1 })
    H.S.crops = { c }
    H.chat("/tbx farm add")
    H.advance(F.SAVE_EVERY + 1)
    t.eq(H.saved("farm", "account").plants[1].rate, 1)
    for _ = 1, 4 do
      c.growthRate, c.nextWaterIn, c.matureIn = c.growthRate + 0.002, c.nextWaterIn - 5, c.matureIn - 5
      H.advance(F.CROPS_EVERY)
    end
    H.advance(F.SAVE_EVERY + 1)
    t.eq(H.saved("farm", "account").plants[1].rate, 1, "a wobble: kept as it was, nothing saved")
    c.growthRate = 2
    H.advance(F.CROPS_EVERY + F.SAVE_EVERY + 1)
    t.eq(H.saved("farm", "account").plants[1].rate, 2, "a real change of rate is saved")
  end)

  -- batches (owner, 2026-12-11: bulk planting, watering and harvesting; 10,000+ plants) ------------------------

  local function field(n, base, x0, fields)          -- n spots, 4 a planter, within 4 m of x0
    local list = {}
    for i = 1, n do
      list[i] = spot(string.format("%012x", base + math.floor((i - 1) / 4)), (i - 1) % 4, x0 + (i % 9) - 4, fields)
    end
    return list
  end
  local function harvest(c)
    for k in pairs(c) do
      if k ~= "id" and k ~= "planter" and k ~= "slot" and k ~= "x" and k ~= "y" and k ~= "z" then c[k] = nil end
    end
    c.stage = "empty"
  end

  t.test("farm batches: bulk planting is one batch; watering within a minute stays one, two minutes apart splits",
    function()
    lot()
    local list = field(400, 0xf00000, 120)
    adopt(list)
    t.ok(H.logged("^Farm: added 100 planters near you%.$"), H.lastLog())
    for _, c in ipairs(list) do
      c.stage, c.name, c.needsWater, c.nextWaterIn, c.matureIn, c.growthRate =
        "sprout", "Royal Elderberry", true, 0, 86400, 0.1
    end
    read()
    t.ok(H.logged("^Farm: planted 400 Royal Elderberry %(Brittany Lot%)%.$"), H.lastLog())
    t.eq(#FA().Plants(), 1, "one batch")
    t.eq(FA().Plants()[1].n, 400)
    t.eq(FA().PlantCount(), 400)
    for i, c in ipairs(list) do c.needsWater, c.watered, c.nextWaterIn = false, true, 3600 + (i % 2) * 50 end
    read()
    t.eq(#FA().Plants(), 1, "watered 50 s apart: still one")
    t.eq(FA().Plants()[1].water, "watered")
    for i, c in ipairs(list) do if i > 300 then c.nextWaterIn = 3600 + 120 end end
    read()
    t.eq(#FA().Plants(), 2, "two minutes apart: two batches")
    local counts = {}
    for _, b in ipairs(FA().Plants()) do counts[#counts + 1] = b.n end
    table.sort(counts)
    t.eq(counts[1] .. "," .. counts[2], "100,300")
    H.chat("/tbx farm list")
    t.ok(H.logged("^  Royal Elderberry x400: water in 1h 0m"), H.lastLog())
    H.S.clock = T0 + 3600 - 60                           -- the reminder counts the plants, both batches of the kind
    for _, c in ipairs(list) do c.nextWaterIn = c.nextWaterIn - (3600 - 60) end
    H.advance(FA().CHECK_EVERY + 1)
    local n = FA().NotesCheck(0)
    t.ok(n and n.text:find(": 400 Royal Elderberry %(Brittany Lot%)%.$"), n and n.text)
    H.advance(FA().SAVE_EVERY + 1)
    local saved = H.saved("farm", "account")
    t.ok(Toolbox.SavedSize(saved) < 6000, "400 plants and 100 planters: " .. Toolbox.SavedSize(saved) .. " bytes")
    for _, c in ipairs(list) do harvest(c) end            -- bulk harvest
    read()
    t.eq(#FA().Plants(), 0, "harvested: gone")
    t.eq(FA().PlanterCount(), 100, "the planters stay yours")
  end)

  t.test("farm batches: plants out of reach are kept; a busy reading cut at 1,000 spots drops nothing", function()
    lot()
    adopt({ growing("aaaaaaaaaaaa", 0, 121, "Carrot", { watered = true, nextWaterIn = 3600 }) })
    H.S.crops = { H.S.crops[1], growing("bbbbbbbbbbbb", 0, 201, "Garlic", { watered = true, nextWaterIn = 7200 }) }
    H.S.pos = { 200, 42, -56 }
    H.advance(1)                                         -- (the game's per-frame position)
    H.chat("/tbx farm add")
    t.eq(#FA().Plants(), 2)
    H.advance(FA().CROPS_FULL_EVERY + 1)
    t.eq(#FA().Plants(), 2, "the carrot 80 m off: not read, kept")
    -- your planter 20 m off behind 1,000 of a neighbor's spots closer to you
    local busy = field(1000, 0xe00000, 200, { stage = "growing", name = "Wheat", growthRate = 1 })
    for _, c in ipairs(busy) do c.z = -56 + 1 end
    local garlic = H.S.crops[2]
    garlic.x = 220
    H.S.crops = busy
    H.S.crops[#H.S.crops + 1] = garlic
    H.advance(FA().CROPS_FULL_EVERY + 1)
    t.eq(#FA().Plants(), 2, "not listed (the 1,000 nearest were the neighbor's): kept")
  end)

  t.test("farm batches: 2.0.0's records (one a plant) are grouped at the first start", function()
    lot()
    local function rec(id, crop, due) return { id = id, plant = "Carrot", raw = "POT_Brittany", scene = "Brittany Lot",
      x = 121, y = 42, z = -56, stage = "plant", water = "watered", due = due, rate = 1, seen = T0, crop = crop,
      by = "shawn" } end
    local v1 = { v = 1, on = true, lead = 15, nextId = 5, hud = true,
      plants = { rec(1, "aaaaaaaaaaaa:1", T0 + 3600), rec(2, "aaaaaaaaaaaa:2", T0 + 3630),
                 rec(3, "bbbbbbbbbbbb:0", T0 + 7200),
                 { id = 4, plant = "Onion", raw = "POT_Brittany", scene = "Brittany Lot", stage = "plant" } },
      planters = { aaaaaaaaaaaa = "POT_Brittany", bbbbbbbbbbbb = "POT_Brittany" } }
    Toolbox.SetSavedVar("farm", Toolbox.ForSaving(v1), "account")
    H.reload()
    t.eq(FA().PlantCount(), 3, "the hovered onion (no spot) left out")
    t.eq(#FA().Plants(), 2, "the two carrots watered 30 s apart: one batch")
    t.eq(FA().PlanterCount(), 2)
    t.eq(FA().GetLead(), 15, "settings kept")
    t.ok(FA().GetHud())
    local saved = H.saved("farm", "account")
    t.eq(saved.v, 2, "saved in the new form at once")
    t.eq(saved.planters.POT_Brittany, "aaaaaaaaaaaa 121 42 -56;bbbbbbbbbbbb 121 42 -56")
    H.S.crops = { growing("aaaaaaaaaaaa", 1, 121, "Carrot", { watered = true, nextWaterIn = 3600 }),
                  growing("aaaaaaaaaaaa", 2, 121, "Carrot", { watered = true, nextWaterIn = 3630 }),
                  growing("bbbbbbbbbbbb", 0, 121, "Carrot", { watered = true, nextWaterIn = 7200 }) }
    read()
    t.eq(FA().PlantCount(), 3, "followed on by the game's reading")
  end)

  t.test("farm batches: 10,000 plants on 2,500 planters in ten places fit the account file", function()
    lot()
    for place = 1, 10 do
      H.S.scene, H.S.sceneRaw = "Lot " .. place, "POT_Lot_Number_" .. place
      H.callback("ShroudOnSceneLoaded", H.S.scene)
      H.S.crops = field(1000, place * 0x10000, 120, { stage = "growing", name = "Royal Elderberry", growthRate = 0.1,
        watered = true, nextWaterIn = 3600 * place, matureIn = 86400 })
      H.chat("/tbx farm add")
      H.advance(1)
    end
    t.eq(FA().PlantCount(), 10000)
    t.eq(FA().PlanterCount(), 2500)
    t.eq(#FA().Plants(), 10, "a batch a place")
    H.advance(FA().SAVE_EVERY + 1)
    local size = Toolbox.SavedSize(H.saved("farm", "account"))
    if os.getenv("STRESS_PRINT") then print("farm: 10,000 plants, 2,500 planters: " .. size .. " bytes") end
    t.ok(size < 85000, size .. " bytes")                -- (81,643 on 2026-12-11)
    H.chat("/tbx farm list")
    t.ok(H.logged("^  Royal Elderberry x1000: water in"), H.lastLog())
  end)

  t.test("farm HUD: lines (pure), the most urgent first across places, with the place's name", function()
    local now = T0
    local plants = {
      { plant = "Carrot", raw = "A", scene = "Owl's Head", stage = "plant", due = now + 3600 },
      { plant = "Red Rose Bush", raw = "B", scene = "Brittany Lot", stage = "plant", due = now + 600 },
      { plant = "Cotton", raw = "A", scene = "Owl's Head", stage = "mature" },
      { plant = "Wheat", raw = "B", scene = "Brittany Lot", stage = "plant", due = now - 60 },
      { plant = "Wheat", raw = "B", scene = "Brittany Lot", stage = "plant", due = now + 60 },
    }
    local lines, more, due = FA().HudLines(plants, now, 5 * 60)
    t.eq(lines[1], "Wheat x2: 1 need water, water in 1m (Brittany Lot)")
    t.eq(lines[2], "Cotton: ready (Owl's Head)")
    t.eq(lines[3], "Red Rose Bush: water in 10m (Brittany Lot)")
    t.eq(lines[4], "Carrot: water in 1h 0m (Owl's Head)")
    t.eq(more, 0)
    t.ok(due, "something due")
    local _, _, soon = FA().HudLines({ plants[2] }, now, 5 * 60)
    t.no(soon, "10 minutes off with Remind me 5 minutes before: not due")
    _, _, soon = FA().HudLines({ plants[2] }, now, 15 * 60)
    t.ok(soon, "within 15 minutes")
    local many = {}
    for i = 1, 7 do many[i] = { plant = "Plant " .. i, raw = "A", scene = "Owl's Head", stage = "mature" } end
    lines, more = FA().HudLines(many, now, 0)
    t.eq(#lines, FA().HUD_LINES)
    t.eq(more, 2)
  end)

  t.test("farm: a kind growing at two speeds (a greenhouse) shows a row for each", function()
    local now = T0
    local plants = {
      { plant = "Wheat", raw = "A", scene = "Owl's Head", stage = "plant", due = now + 1800, rate = 2, n = 10 },
      { plant = "Wheat", raw = "A", scene = "Owl's Head", stage = "plant", due = now + 3600, rate = 1, n = 20 },
      { plant = "Wheat", raw = "A", scene = "Owl's Head", stage = "plant", due = now + 4000, rate = 1.004, n = 5 },
      { plant = "Carrot", raw = "A", scene = "Owl's Head", stage = "plant", due = now + 900, rate = 0.5 },
    }
    local lines = FA().HudLines(plants, now, 0)
    t.eq(lines[1], "Carrot: water in 15m (x0.5) (Owl's Head)")
    t.eq(lines[2], "Wheat x10: water in 30m (x2) (Owl's Head)")
    t.eq(lines[3], "Wheat x25: water in 1h 0m (Owl's Head)", "the normal speed, a wobble included")
    t.eq(#lines, 3)
  end)

  t.test("farm HUD: off at first; on, a strip only while something is due; with settings open to place it", function()
    lot()
    adopt({ growing("aaaaaaaaaaaa", 1, 121, "Red Rose Bush", { watered = true, nextWaterIn = 3600 }) })
    local wait = FA().CROPS_EVERY + FA().CHECK_EVERY + 1
    H.advance(wait)
    t.eq(H.S.frames.toolbox_farmhud, nil, "off at first")
    H.chat("/tbx farm hud")
    t.ok(H.logged("^Farm HUD: on"), H.lastLog())
    t.ok(H.saved("farm", "account").hud == true, "saved")
    t.eq(H.S.frames.toolbox_farmhud, nil, "nothing due: no strip")
    H.S.crops[1].watered, H.S.crops[1].nextWaterIn, H.S.crops[1].needsWater = false, 0, true
    H.advance(wait)
    local f = H.S.frames.toolbox_farmhud
    t.ok(f and f.visible ~= false, "shown: it needs water")
    t.eq(f:Find("fh_title").text, "Farm")
    t.eq(f:Find("fh_1").text, "Red Rose Bush: need water (Brittany Lot)")
    t.ok(f:Find("fh_2").visible == false, "one line")
    H.S.crops[2] = spot("aaaaaaaaaaaa", 2, 122, { stage = "mature", name = "Cotton" })
    H.advance(wait)
    t.eq(f:Find("fh_2").text, "Cotton: ready (Brittany Lot)", "a line added in place")
    t.ok(f:Find("fh_2").visible ~= false)
    H.S.crops[1].watered, H.S.crops[1].nextWaterIn, H.S.crops[1].needsWater = true, 7200, false
    H.S.crops[2] = spot("aaaaaaaaaaaa", 2, 122)        -- harvested
    H.advance(wait)
    t.eq(H.S.frames.toolbox_farmhud, nil, "watered and harvested: taken down")
    H.chat("/tbx config")
    H.advance(1)
    f = H.S.frames.toolbox_farmhud
    t.ok(f and f.visible ~= false, "with settings open, to place it")
    t.eq(f:Find("fh_title").text, "Farm: nothing due")
    t.eq(f:Find("fh_1").text, "Red Rose Bush: water in 2h 0m (Brittany Lot)")
    H.closeWindow("toolbox_config")
    H.advance(1)
    t.eq(H.S.frames.toolbox_farmhud, nil, "settings closed: gone again")
    H.chat("/tbx farm hud off")
    t.no(FA().GetHud())
  end)

  t.test("farm HUD: settings: the Crafting page's toggle, shade and position row; kept across a restart", function()
    lot()
    H.chat("/tbx config")
    local c = H.config()
    t.ok(c:Find("fa_hud").value == false, "off")
    H.change("toolbox_config", "fa_hud", true)
    t.ok(FA().GetHud())
    H.change("toolbox_config", "fa_hud_shade", 30)
    t.eq(FA().GetHudShade(), 30)
    H.advance(1)
    t.ok(H.S.frames.toolbox_farmhud ~= nil, "shown to place it")
    H.click("toolbox_config", "fahud_right")
    local x = FA().Strip.GetPosition()
    t.eq(x, FA().HUD_HOME[1] + 10)
    H.change("toolbox_config", "fa_on", false)
    t.ok(c:Find("fa_hud").enabled == false, "greyed out with the tracker off")
    H.advance(1)
    t.eq(H.S.frames.toolbox_farmhud, nil, "the tracker off: no strip")
    H.change("toolbox_config", "fa_on", true)
    H.advance(FA().SAVE_EVERY + 1)
    H.restart(nil, true)
    t.ok(FA().GetHud(), "kept")
    t.eq(FA().GetHudShade(), 30)
  end)

  t.test("farm: the bearing to a spot (pure): north +z, east +x, the scene's compass turn added", function()
    local B = Toolbox.Farm.Bearing
    t.eq(B(0, 0, 0, 10, 0), 0)
    t.eq(B(0, 0, 10, 0, 0), 90)
    t.eq(B(0, 0, 0, -10, 0), 180)
    t.eq(B(0, 0, -10, 0, 0), 270)
    t.eq(B(0, 0, 10, 0, -90), 0, "turned a quarter")
    t.eq(B(5, 5, 5, 5, 0), nil, "standing on it")
  end)

  t.test("farm: Find dry plants: the beacon on the nearest needing water, the next as each is watered, the HUD's way",
    function()
    lot()
    H.S.files["toolbox/skillmarks.png"] = true
    local dry = { needsWater = true, nextWaterIn = 0 }
    adopt({ growing("aaaaaaaaaaaa", 1, 121, "Red Rose Bush", { watered = true, nextWaterIn = 3600 }),
            growing("aaaaaaaaaaaa", 2, 125, "Red Rose Bush", dry),
            growing("bbbbbbbbbbbb", 1, 128, "Carrot", { needsWater = true, nextWaterIn = 0 }) })
    t.no(FA().GetHud(), "the HUD setting is off")
    H.S.beacon = nil
    H.chat("/tbx farm dry")
    t.ok(H.logged("^Farm: 2 plants in Brittany Lot need water%. Your compass points at the nearest, Red Rose Bush,"
      .. " 5 m away"), H.lastLog())
    t.ok(FA().IsFinding())
    t.eq(H.S.beacon and (H.S.beacon[1] .. "," .. H.S.beacon[4]), "125,Farm: Red Rose Bush")
    local f = H.S.frames.toolbox_farmhud
    t.ok(f and f.visible ~= false, "the strip shows while finding, the HUD setting off too")
    t.eq(f:Find("fh_dry").text, "Dry: 2 here; Red Rose Bush, 5 m")
    H.advance(1)
    local arrow = f:Find("fh_dry_arrow")
    t.ok(arrow and type(arrow.following) == "table", "the game turns the arrow")
    t.eq(arrow.following.offset .. "," .. tostring(arrow.following.reverse), "90,true", "east, as you face north")
    H.S.heading = 90                                     -- facing east: the bearing stays (the game turns it)
    H.advance(1)
    t.eq(arrow.following.offset, 90)
    H.S.crops[2].needsWater, H.S.crops[2].watered, H.S.crops[2].nextWaterIn = false, true, 3600
    read()
    t.eq(H.S.beacon[1] .. "," .. H.S.beacon[4], "128,Farm: Carrot", "watered: the next")
    f = H.S.frames.toolbox_farmhud
    t.eq(f:Find("fh_dry").text, "Dry: 1 here; Carrot, 8 m")
    H.S.crops[3].needsWater, H.S.crops[3].watered, H.S.crops[3].nextWaterIn = false, true, 3600
    read()
    t.ok(H.logged("^Farm: every plant of yours in Brittany Lot is watered%.$"), H.lastLog())
    t.no(FA().IsFinding())
    t.eq(H.S.beacon, nil, "our beacon taken down")
    t.eq(H.S.frames.toolbox_farmhud, nil, "the strip goes with it (the HUD setting off)")
    H.chat("/tbx farm dry")
    t.ok(H.logged("^Farm: nothing of yours in Brittany Lot needs water right now%.$"), H.lastLog())
    t.no(FA().IsFinding())
  end)

  t.test("farm: Find ripe plants from the Farm HUD's icons; one finder at a time; done when all are harvested",
    function()
    lot()
    H.S.files["toolbox/skillmarks.png"] = true
    adopt({ spot("aaaaaaaaaaaa", 1, 124, { stage = "mature", name = "Carrot" }),
            spot("aaaaaaaaaaaa", 2, 130, { stage = "mature", name = "Carrot" }),
            growing("bbbbbbbbbbbb", 1, 122, "Wheat", { needsWater = true, nextWaterIn = 0 }) })
    H.chat("/tbx farm hud on")
    H.advance(FA().CHECK_EVERY + 1)
    local f = H.S.frames.toolbox_farmhud
    t.ok(f, "the HUD shows: something is due")
    local LN = Toolbox.Launcher
    t.eq(f:Find("fh_find_dry").style.opacity, LN.DIM, "the icons dimmed: nothing running")
    t.eq(f:Find("fh_find_ripe").style.opacity, LN.DIM)
    t.eq(f:Find("fh_find_ripe").uv[1], Toolbox.MarkUV(5, true)[1], "the wheat")
    H.clickHud("toolbox_farmhud", "fh_find_ripe")
    t.ok(FA().IsFinding("ripe"), H.lastLog())
    t.ok(H.logged("^Farm: 2 plants in Brittany Lot are ready to harvest%. Your compass points at the nearest, Carrot,"
      .. " 4 m away, and moves to the next as you harvest them"), H.lastLog())
    t.eq(H.S.beacon[1] .. "," .. H.S.beacon[4], "124,Farm: Carrot")
    f = H.S.frames.toolbox_farmhud
    t.eq(f:Find("fh_dry").text, "Ripe: 2 here; Carrot, 4 m")
    t.eq(f:Find("fh_find_ripe").style.opacity, LN.LIT, "lit while it runs")
    t.eq(f:Find("fh_find_ripe").tooltip, "Stop finding ripe plants")
    H.clickHud("toolbox_farmhud", "fh_find_dry")         -- the other one: it takes over
    t.ok(FA().IsFinding("dry"), H.lastLog())
    t.no(FA().IsFinding("ripe"))
    t.eq(H.S.beacon[1] .. "," .. H.S.beacon[4], "122,Farm: Wheat")
    f = H.S.frames.toolbox_farmhud
    t.eq(f:Find("fh_find_ripe").style.opacity, LN.DIM)
    t.eq(f:Find("fh_find_dry").style.opacity, LN.LIT)
    H.chat("/tbx farm ripe")
    t.ok(FA().IsFinding("ripe"))
    H.chat("/tbx farm")
    t.eq(H.S.windows.toolbox_farm:Find("fa_ripe").text, "Stop")
    t.eq(H.S.windows.toolbox_farm:Find("fa_dry").text, "Find dry")
    H.S.crops[1].stage, H.S.crops[1].name = "empty", nil   -- harvested: the next
    read()
    read()                                               -- (the finder's start read afresh: the next one waits)
    t.eq(H.S.beacon[1] .. "," .. H.S.beacon[4], "130,Farm: Carrot")
    H.S.crops[2].stage, H.S.crops[2].name = "empty", nil
    read()
    t.ok(H.logged("^Farm: every ripe plant of yours in Brittany Lot is harvested%.$"), H.logs())
    t.no(FA().IsFinding())
    t.eq(H.S.beacon, nil, "our beacon taken down")
    t.eq(H.S.windows.toolbox_farm:Find("fa_ripe").text, "Find ripe")
    H.advance(1)
    H.clickHud("toolbox_farmhud", "fh_find_ripe")
    t.ok(H.logged("^Farm: nothing of yours in Brittany Lot is ready to harvest%.$"), H.lastLog())
    H.chat("/tbx farm ripe stop")
    t.ok(H.logged("^Farm: not looking for ripe plants%.$"), H.lastLog())
  end)

  t.test("farm: Find dry plants: the player's own beacon kept; the window's button; a scene change stops it; none here",
    function()
    lot()
    adopt({ growing("aaaaaaaaaaaa", 1, 125, "Red Rose Bush", { needsWater = true, nextWaterIn = 0 }) })
    H.chat("/tbx farm")
    local win = H.S.windows.toolbox_farm
    t.eq(win:Find("fa_dry").text, "Find dry")
    H.click("toolbox_farm", "fa_dry")
    t.ok(FA().IsFinding(), H.lastLog())
    t.eq(win:Find("fa_dry").text, "Stop")
    H.S.beacon = { 1, 2, 3, "My house" }                 -- the player set their own since
    H.click("toolbox_farm", "fa_dry")
    t.no(FA().IsFinding())
    t.ok(H.logged("^Farm: stopped looking for dry plants%.$"), H.lastLog())
    t.eq(H.S.beacon[4], "My house", "not ours: kept")
    t.eq(win:Find("fa_dry").text, "Find dry")
    H.chat("/tbx farm dry")
    t.ok(FA().IsFinding())
    H.chat("/tbx farm dry debug")
    t.ok(H.logged("^  target Red Rose Bush %(aaaaaaaaaaaa:1%) at 125, 42, %-56: 5%.0 m, bearing 90; 1 left"), H.logs())
    H.S.scene, H.S.sceneRaw, H.S.sceneInfo = "Britain", "Novia_R4_City_Britain", {}
    H.callback("ShroudOnSceneLoaded", H.S.scene)
    H.advance(2)
    t.no(FA().IsFinding())
    t.ok(H.logged("^Farm: stopped looking for dry plants %(you left Brittany Lot%)%.$"), H.lastLog())
    H.chat("/tbx farm dry")
    t.ok(H.logged("^Farm: no planters of yours are known here"), H.lastLog())
    H.chat("/tbx farm dry stop")
    t.ok(H.logged("^Farm: not looking for dry plants%.$"), H.lastLog())
  end)

  t.test("farm: Find dry plants across two kinds: all of the first watered at once, the second next", function()
    lot()
    local list = field(16, 0xc00000, 120)
    for i, c in ipairs(list) do
      c.stage, c.name, c.growthRate, c.needsWater, c.nextWaterIn, c.matureIn =
        "growing", i <= 8 and "Tomato" or "Carrot", 1, true, 0, 86400
    end
    adopt(list)
    H.chat("/tbx farm dry")
    t.ok(H.logged("^Farm: 16 plants in Brittany Lot need water"), H.lastLog())
    local first = H.S.beacon[4]
    local other = first == "Farm: Tomato" and "Carrot" or "Tomato"
    for _, c in ipairs(list) do                          -- a bulk watering of the first kind
      if "Farm: " .. c.name == first then c.needsWater, c.watered, c.nextWaterIn = false, true, 3600 end
    end
    read()
    t.ok(FA().IsFinding())
    t.eq(H.S.beacon[4], "Farm: " .. other, "the other kind next")
    t.ok(H.logged("^Farm: next, " .. other .. ", %d+ m away %(8 left to water%)%.$"), H.lastLog())
    t.ok(H.S.frames.toolbox_farmhud:Find("fh_dry").text:find("^Dry: 8 here; " .. other), "the HUD follows")
    H.chat("/tbx farm dry debug")
    t.ok(H.logged("^  " .. other .. ": 8 dry, 0 ripe of 8$"), H.logs())
  end)

  t.test("farm yields (pure): an item's kind by shared words, the split, the chat text, shares", function()
    local F = Toolbox.Farm
    local plants = { ["Red Rose Bush"] = 3, ["Royal Elderberry"] = 5 }
    t.eq(F.YieldKind(plants, "Red Rose"), "Red Rose Bush")
    t.eq(F.YieldKind(plants, "Elderberry"), "Royal Elderberry")
    t.eq(F.YieldKind(plants, "Royal Elderberry Seed"), "Royal Elderberry")
    t.eq(F.YieldKind(plants, "Something Else"), "Royal Elderberry", "no word shared: the kind harvested most")
    local split, order = F.SplitHarvest(plants, { { name = "Red Rose", n = 6 }, { name = "Elderberry", n = 20 },
      { name = "Red Rose", n = 3 }, { name = "Red Rose Bush Seed", n = 1 } })
    t.eq(split["Red Rose Bush"]["Red Rose"], 9)
    t.eq(table.concat(order["Red Rose Bush"], "|"), "Red Rose|Red Rose Bush Seed")
    t.eq(split["Royal Elderberry"].Elderberry, 20)
    local price = function(name) return ({ ["Red Rose"] = 10, ["Red Rose Bush Seed"] = 40 })[name] end
    t.eq(F.HarvestText("Red Rose Bush", 3, split["Red Rose Bush"], order["Red Rose Bush"], price),
      "harvested 3 Red Rose Bush: 9 Red Rose, 1 Red Rose Bush Seed (about 130g)")
    t.eq(F.HarvestText("Red Rose Bush", 3, split["Red Rose Bush"], order["Red Rose Bush"], function() return nil end),
      "harvested 3 Red Rose Bush: 9 Red Rose, 1 Red Rose Bush Seed", "no value unless every item has a price")
    t.eq(F.HarvestText("Carrot", 2, {}, {}, price), "harvested 2 Carrot: nothing came to your bags")
    t.eq(F.ShareText(32, 8), "4.0 each")
    t.eq(F.ShareText(1, 40), "2.5%")
    local y = {}
    for i = 1, F.YIELD_ITEMS + 2 do F.AddYield(y, "shawn", "Carrot", 1, { ["Item " .. i] = i }) end
    local n = 0
    for _ in pairs(y.shawn.Carrot.items) do n = n + 1 end
    t.eq(n, F.YIELD_ITEMS, "the least given dropped")
    t.eq(y.shawn.Carrot.items["Item 1"], nil)
    t.eq(y.shawn.Carrot.h .. "," .. y.shawn.Carrot.p, (F.YIELD_ITEMS + 2) .. "," .. (F.YIELD_ITEMS + 2))
  end)

  t.test("farm yields: a bulk harvest's items, seeds and decorative plants too, in chat and the Yields view", function()
    lot()
    local list = field(8, 0xd00000, 120)
    for _, c in ipairs(list) do c.stage, c.name, c.growthRate, c.growth = "mature", "Red Rose Bush", 1, 1 end
    adopt(list)
    H.items({ { "Iron Ore", 2 } })                       -- long before the harvest: not part of it
    H.advance(Toolbox.Farm.GAINS_KEEP + 1)
    H.items({ { "Red Rose", 20 }, { "Bucket of Water", 1, { itemClass = "Water" } } })
    for i, c in ipairs(list) do if i <= 5 then harvest(c) end end
    H.items({ { "Red Rose", 12 }, { "Red Rose Bush Seed", 1, { itemClass = "Seed" } } })
    read()
    t.no(H.logged("^Farm: harvested"), "still gathering its items")
    for i, c in ipairs(list) do if i > 5 then harvest(c) end end
    H.items({ { "Decorative Red Rose Bush", 1, { itemType = "decoration" } } })
    read()
    H.advance(Toolbox.Farm.HARVEST_AFTER + 1)
    t.ok(H.logged("^Farm: harvested 8 Red Rose Bush: 32 Red Rose, 1 Red Rose Bush Seed, 1 Decorative Red Rose Bush"
      .. " %(Brittany Lot%)%.$"), H.logs())
    t.no(H.logged("Iron Ore"), "an item from before the harvest isn't counted")
    H.chat("/tbx farm yields")
    t.ok(H.logged("^Red Rose Bush: 8 harvested$"), H.logs())
    t.ok(H.logged("^  Red Rose: 4%.0 each$"), H.logs())
    t.ok(H.logged("^  Red Rose Bush Seed: 12%.5%%$"), H.logs())
    H.chat("/tbx farm yields debug")
    t.ok(H.logged("^  1 Decorative Red Rose Bush %(itemType decoration, itemClass nil%)$"), H.logs())
    H.chat("/tbx farm")
    H.click("toolbox_farm", "fa_view")
    local w = H.S.windows.toolbox_farm
    t.eq(w:Find("fa_view").text, "Plants")
    local r1, r2 = w:Find("fa_row_1"), w:Find("fa_row_2")
    t.eq(r1.children[1].text .. " | " .. r1.children[2].text .. " | " .. r1.children[3].text,
      "Red Rose Bush | 8 harvested | Reset")
    t.eq(r2.children[1].text .. " | " .. r2.children[2].text, "  Red Rose | 4.0 each")
    t.ok(r2.children[3].visible == false, "an item line has no button")
    H.S.crops = {}
    for _, c in ipairs(list) do H.S.crops[#H.S.crops + 1] = c end
    H.advance(Toolbox.Farm.SAVE_EVERY + 1)
    H.restart(nil, true)
    H.S.clock = T0 + 100
    H.chat("/tbx farm yields")
    t.ok(H.logged("^  Red Rose: 4%.0 each$"), "kept across a restart")
    H.chat("/tbx farm")
    H.click("toolbox_farm", "fa_view")
    H.call(function() H.S.windows.toolbox_farm:Find("fa_row_1").children[3].onClick() end)
    H.call(function() H.S.windows.toolbox_farm:Find("fa_row_1").children[3].onClick() end)
    t.ok(H.logged("^Farm: cleared your Red Rose Bush yields%.$"), H.lastLog())
    t.eq(next(Toolbox.Farm.Yields() or {}), nil, "nothing left")
    H.chat("/tbx farm yields")
    t.ok(H.logged("^Farm: no harvests counted yet for this character%.$"), H.lastLog())
  end)

  t.test("farm yields: harvested and planted again between two readings; crafting at a station doesn't count",
    function()
    lot()
    adopt({ growing("aaaaaaaaaaaa", 1, 121, "Carrot", { stage = "mature" }),
            growing("aaaaaaaaaaaa", 2, 122, "Carrot", { stage = "mature" }) })
    H.items({ { "Carrot", 8 } })
    for _, c in ipairs(H.S.crops) do c.stage, c.needsWater, c.nextWaterIn = "sprout", true, 0 end   -- replanted
    read()
    H.advance(Toolbox.Farm.HARVEST_AFTER + 1)
    t.ok(H.logged("^Farm: harvested 2 Carrot: 8 Carrot %(Brittany Lot%)%.$"), H.logs())
    H.craftingState{ open = true, station = "Planter Box" }   -- planting: counted
    for _, c in ipairs(H.S.crops) do c.stage = "mature" end
    read()
    H.items({ { "Carrot", 6 } })
    for _, c in ipairs(H.S.crops) do c.stage, c.needsWater, c.nextWaterIn = "sprout", true, 0 end
    read()
    H.advance(Toolbox.Farm.HARVEST_AFTER + 1)
    t.ok(H.logged("^Farm: harvested 2 Carrot: 6 Carrot"), H.lastLog())
    H.craftingState{ open = true, station = "Anvil" }
    for _, c in ipairs(H.S.crops) do c.stage = "mature" end
    read()
    H.items({ { "Carrot", 5 } })
    for _, c in ipairs(H.S.crops) do harvest(c) end
    read()
    H.advance(Toolbox.Farm.HARVEST_AFTER + 1)
    t.ok(H.logged("^Farm: harvested 2 Carrot: nothing came to your bags"), H.lastLog())
  end)

  t.test("farm: Find dry plants: within 3 metres the arrow flashes and the line says here", function()
    lot()
    H.S.files["toolbox/skillmarks.png"] = true
    adopt({ growing("aaaaaaaaaaaa", 1, 125, "Carrot", { needsWater = true, nextWaterIn = 0, y = 43.2 }) })
    H.chat("/tbx farm dry")
    H.advance(1, 0.5)
    local f = H.S.frames.toolbox_farmhud
    t.eq(f:Find("fh_dry").text, "Dry: 1 here; Carrot, 5 m")
    local arrow = f:Find("fh_dry_arrow")
    t.eq(arrow.tint, Toolbox.Launcher.COLOR, "not yet")
    H.S.pos = { 122.4, 42, -57.3 }                       -- under 3 m across the ground (the planter stands higher)
    H.advance(0.5, 0.5)
    t.eq(f:Find("fh_dry").text, "Dry: 1 here; Carrot: here")
    local seen = {}
    for _ = 1, 4 do
      H.advance(0.5, 0.5)
      seen[arrow.tint] = true
    end
    t.ok(seen[Toolbox.Farm.DRY_FLASH] and seen[Toolbox.Launcher.COLOR], "flashing")
    t.ok(arrow.visible ~= false, "shown while close")
    H.S.pos = { 120, 42, -56 }
    H.advance(1, 0.5)
    t.eq(arrow.tint, Toolbox.Launcher.COLOR, "away again: steady")
    t.eq(f:Find("fh_dry").text, "Dry: 1 here; Carrot, 5 m")
  end)
end
