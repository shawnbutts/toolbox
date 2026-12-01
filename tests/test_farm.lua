-- The farming probe (Toolbox.Farm, end of daily.lua): what the game says is under the mouse, for the farmer's helper.
local H = require("harness")

return function(t)
  t.test("farm probe: prints each new reading under the mouse for its time, then stops", function()
    H.boot()
    H.chat("/tbx farm probe 20")
    t.ok(H.logged("^Farm probe: for 20 seconds"), H.lastLog())
    H.S.underMouse = { kind = "object", name = "Carrot Plant", text = "Carrot Plant\nNeeds water\n18h left", id = 12 }
    H.advance(1)
    t.ok(H.logged("^Under the mouse: object 'Carrot Plant' %(id 12%): Carrot Plant / Needs water / 18h left$"),
      H.lastLog())
    H.clearLogs()
    H.advance(3)
    t.no(H.logged("Under the mouse"), "the same reading isn't repeated")
    H.S.underMouse = { kind = "deco", name = "Growing plant (Royal Elderberry Plant)\nGrowth Rate x0.1\nNeeds Water",
                       text = "Growing plant (Royal Elderberry Plant)\nGrowth Rate x0.1\nNeeds Water", id = 805302915 }
    H.advance(1)                                         -- the game sends the tooltip as the name too (2026-12-01)
    t.ok(H.logged("^Under the mouse: deco 'Growing plant %(Royal Elderberry Plant%)' %(id 805302915%): Growing plant"
      .. " %(Royal Elderberry Plant%) / Growth Rate x0%.1 / Needs Water$"), H.lastLog())
    H.clearLogs()
    H.S.underMouse = { kind = "ui", name = "Backpack", text = "", id = -1 }
    H.advance(1)
    t.no(H.logged("Under the mouse"), "the UI is left out")
    H.S.underMouse = { kind = "object", name = "Garlic Plant", text = string.rep("x", 400), id = 13 }
    H.advance(1)
    t.ok(H.logged("Garlic Plant' %(id 13%): x+%.%.%.$"), "a long text cut in chat")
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
      H.chat("/tbx farm probe stop")
      t.ok(H.logged("not running"), H.lastLog())
      H.chat("/tbx farm")
      t.ok(H.logged("farm probe %[seconds%]"), H.lastLog())
    end)
    H.apiVersion = nil
    if not ok then error(err, 0) end
  end)
end
