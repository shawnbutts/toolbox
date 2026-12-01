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
    H.apiVersion = 51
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
    H.apiVersion = nil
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
  local function hover(id, text)
    H.S.underMouse = { kind = "deco", name = text, text = text, id = id }
    H.advance(1)
  end
  local function plant(seed, left)                       -- a seed planted at a planter
    H.S.inventory = { { name = seed, quantity = left + 1, itemClass = "Seed", itemType = "other" } }
    H.craftingState{ open = true, station = "Planter Box", busy = true }
    H.S.inventory[1].quantity = left
    H.inventoryChanged()
    H.craftingState{ open = false }
  end

  t.test("farm: tooltips read (stage, water, next watering, growth rate); durations; a seed's plant", function()
    H.boot()
    local p = FA().Parse("Growing sprout (Red Rose Bush)\nWatered\nNext watering in: 7h 59m")
    t.eq(p.stage, "sprout")
    t.eq(p.plant, "Red Rose Bush")
    t.eq(p.water, "watered")
    t.eq(p.dueIn, 7 * 3600 + 59 * 60)
    p = FA().Parse("Growing plant (Royal Elderberry Plant)\nGrowth Rate x0.1\nNeeds Water")
    t.eq(p.stage, "plant")
    t.eq(p.rate, 0.1)
    t.eq(p.water, "needs")
    t.eq(FA().Parse("Mature plant (Blue Rose Bush)").stage, "mature")
    t.eq(FA().Parse("Unused soil").stage, "soil")
    t.eq(FA().Parse("Small Planting Bed\nItem Permissions: Kindred (placed by you)"), nil)
    t.eq(FA().Parse("Iron Chest (Locked)"), nil, "a deco with brackets isn't a plant")
    t.eq(FA().Duration("2d 3h"), 2 * 86400 + 3 * 3600)
    t.eq(FA().PlantOfSeed("Red Rose Bush Seed"), "Red Rose Bush")
    t.eq(FA().Left(2 * 3600 + 10 * 60 + 30), "2h 10m")
  end)

  t.test("farm: a seed planted at a planter is noted, tied to the soil hovered; watering sets the next", function()
    lot()
    hover(100, "Unused soil")
    plant("Red Rose Bush Seed", 5)
    t.ok(H.logged("^Farm: planted Red Rose Bush %(Brittany Lot%)%. Water it, then rest the pointer on it to start its"
      .. " timer%.$"), H.lastLog())
    H.advance(Toolbox.Farm.CHECK_EVERY + 1)
    t.eq(FA().NotesCheck(0), nil, "no reminder for the first watering: you're there")
    local r = FA().Plants()[1]
    t.eq(#FA().Plants(), 1)
    t.eq(r.planted, T0)
    t.eq(r.water, "needs")
    hover(100, "Growing sprout (Red Rose Bush)\nNeeds Water")
    t.eq(#FA().Plants(), 1, "the same plant (its soil's id)")
    hover(100, "Growing sprout (Red Rose Bush)\nWatered\nNext watering in: 7h 59m")
    t.eq(r.due, T0 + 7 * 3600 + 59 * 60)
    t.eq(r.water, "watered")
    H.advance(Toolbox.Farm.SAVE_EVERY + 1)
    local saved = H.saved("farm", "account")
    t.ok(saved and saved.plants and #saved.plants == 1, "saved account-wide")
    H.craftingState{ open = true, station = "Blacksmith Anvil", busy = true }   -- not a planter
    H.S.inventory = { { name = "Red Rose Bush Seed", quantity = 1, itemClass = "Seed" } }
    H.inventoryChanged()
    t.eq(#FA().Plants(), 1, "a seed leaving elsewhere isn't a planting")
  end)

  t.test("farm: after a relog, a plant is found again by its time left; soil under it means it's gone", function()
    lot()
    hover(1, "Growing sprout (Red Rose Bush)\nWatered\nNext watering in: 2h 0m")
    hover(2, "Growing sprout (Red Rose Bush)\nWatered\nNext watering in: 6h 0m")
    t.eq(#FA().Plants(), 2, "found by hovering")
    H.advance(Toolbox.Farm.SAVE_EVERY + 1)
    H.restart(nil, true)
    H.S.clock = T0 + 3600
    H.S.scene, H.S.sceneRaw, H.S.sceneInfo = "Brittany Lot", "POT_Brittany", { isPot = true }
    H.callback("ShroudOnSceneLoaded", H.S.scene)
    H.advance(1)
    hover(77, "Growing sprout (Red Rose Bush)\nWatered\nNext watering in: 5h 0m")   -- the 6h one, an hour on
    t.eq(#FA().Plants(), 2, "matched, not a new one")
    local due = {}
    for _, r in ipairs(FA().Plants()) do due[#due + 1] = r.due end
    table.sort(due)
    t.eq(due[2], T0 + 6 * 3600, "the matching one's due")
    hover(77, "Unused soil")
    t.eq(#FA().Plants(), 1, "harvested or dug up: gone")
  end)

  t.test("farm: reminders before water is due, ready to harvest, a login summary; once each", function()
    lot()
    hover(1, "Growing sprout (Red Rose Bush)\nWatered\nNext watering in: 1h 0m")
    hover(2, "Growing sprout (Red Rose Bush)\nWatered\nNext watering in: 1h 2m")
    hover(3, "Mature plant (Blue Rose Bush)")
    H.advance(Toolbox.Farm.CHECK_EVERY + 1)
    local n = FA().NotesCheck(0)
    t.ok(n and n.text:find("Ready to harvest: 1 Blue Rose Bush %(Brittany Lot%)%."), n and n.text)
    local seen = n.seen
    H.S.clock = T0 + 3600 - 4 * 60                       -- 4 minutes before the first (lead 5)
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
    t.ok(n and n.text:find("^Farm: 2 plants need water, 1 is ready to harvest %(Brittany Lot%)%.$"), n and n.text)
  end)

  t.test("farm: the Farm window lists places and plants, Compass and Forget (twice); the menu opens it", function()
    lot()
    hover(1, "Growing sprout (Red Rose Bush)\nNeeds Water")
    hover(2, "Growing sprout (Red Rose Bush)\nWatered\nNext watering in: 3h 0m")
    hover(3, "Growing plant (Carrot)\nWatered\nNext watering in: 1h 30m")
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

  t.test("farm: only in a player town or a scene with your plants; off notes nothing; no clock, no tracker", function()
    H.boot()
    H.S.clock = T0
    hover(1, "Growing sprout (Red Rose Bush)\nNeeds Water")
    t.eq(#FA().Plants(), 0, "an adventure area isn't watched")
    lot()
    H.chat("/tbx farm off")
    hover(1, "Growing sprout (Red Rose Bush)\nNeeds Water")
    t.eq(#FA().Plants(), 0, "off")
    H.chat("/tbx farm on")
    hover(2, "Growing sprout (Red Rose Bush)\nNeeds Water")
    t.eq(#FA().Plants(), 1)
    H.boot()
    H.S.noClock = true
    t.eq(FA().Has(), false)
    H.chat("/tbx farm list")
    t.ok(H.logged("needs the computer's clock"), H.lastLog())
    H.S.noClock = nil
  end)
end
