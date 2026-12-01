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
      H.chat("/tbx farm")
      t.ok(H.logged("farm probe %[seconds%]"), H.lastLog())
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
end
