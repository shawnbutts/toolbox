-- The pet strip (Toolbox.Pet, in vitals.lua): your pet's name, health and effects; a click dismisses a pet command
-- (API 49).
local H = require("harness")

return function(t)
  local PE = function() return Toolbox.Pet end
  local function frame() return H.S.frames.toolbox_pet end
  local function shown() return frame() ~= nil and frame().visible ~= false end
  local KITTY = { name = "kitty\n<Tester>", hp = 300, maxHp = 400, buffs = {
    { name = "Pet Speed", id = 11, left = 500, total = 600, dismissable = true },
    { name = "Poisoned", id = 12, debuff = true, left = 20, total = 30 },
    { name = "Regeneration", id = 13, left = 40, total = 60 },
    { name = "Aura", id = 14 },
  } }
  local function copyPet()
    local p = { name = KITTY.name, hp = KITTY.hp, maxHp = KITTY.maxHp, buffs = {} }
    for i, b in ipairs(KITTY.buffs) do
      p.buffs[i] = { name = b.name, id = b.id, debuff = b.debuff, left = b.left, total = b.total,
                     dismissable = b.dismissable }
    end
    return p
  end
  local function icon(j)
    local row = frame():Find("pe_fx_" .. j)
    if not row or row.visible == false then return nil end
    local i = frame():Find("pe_fxi_" .. j)
    return { tex = i.texture, tip = i.tooltip, border = row.style.borderWidth }
  end
  local function clickIcon(j)
    local el = frame():Find("pe_fxi_" .. j)
    H.S.gesture = true
    local ok, err = pcall(H.call, el.onClick, el)
    H.S.gesture, H.S.gestureUses = false, 0
    if not ok then error(err, 2) end
  end
  local function withApi(v, fn)
    H.apiVersion = v
    local ok, err = pcall(fn)
    H.apiVersion = nil
    if not ok then error(err, 0) end
  end

  t.test("model: the name without its owner, effects debuffs first then the soonest, lasting ones last", function()
    H.boot()
    t.eq(PE().Name("kitty\n<Tester>"), "kitty")
    t.eq(PE().Name("Rex <Tester>"), "Rex")
    t.eq(PE().Name(nil), "")
    local out = { n = 0, list = {} }
    PE().Collect({
      { RuneName = "B", RuneId = 2, Effects = { { CurrentDuration = 50, TotalDuration = 60 } } },
      { RuneName = "Lasting", RuneId = 3, Effects = {} },
      { RuneName = "D", RuneId = 4, IsDebuff = true, Effects = { { CurrentDuration = 90, TotalDuration = 90 } } },
      { RuneName = "A", RuneId = 1, Effects = { { CurrentDuration = 5, TotalDuration = 10 },
                                                 { CurrentDuration = 8, TotalDuration = 30 } } },
      { RuneName = "" },
    }, out)
    t.eq(out.n, 4)
    t.eq(out.list[1].name, "D", "debuffs first")
    t.eq(out.list[2].name, "A")
    t.eq(out.list[2].left, 8, "a rune's longest effect")
    t.eq(out.list[2].total, 30)
    t.eq(out.list[3].name, "B")
    t.eq(out.list[4].name, "Lasting", "no time: last")
    PE().Collect({}, out)
    t.eq(out.n, 0)
    t.eq(#out.list, 0, "reused, emptied")
  end)

  t.test("off by default; on, it shows while your pet is out", function()
    H.boot()
    t.eq(PE().GetShow(), false)
    t.eq(frame(), nil, "no strip")
    H.chat("/tbx pet on")
    H.advance(1)
    t.eq(H.saved("pet").show, true)
    t.no(shown(), "no pet: hidden")
    H.setPet(copyPet())
    H.advance(1)
    t.ok(shown(), "the pet is out")
    t.eq(frame():Find("pe_name").text, "kitty", "its name, without the owner")
    t.eq(frame():Find("pe_hp").value, 0.75)
    t.eq(frame():Find("pe_pct").text, "75%")
    H.setPet(nil)
    H.advance(1)
    t.no(shown(), "gone with the pet")
  end)

  t.test("its effects: icons, debuffs outlined, the soonest first, the game's wedge", function()
    H.boot()
    H.S.skillIcons = { ["Pet Speed"] = 501, Poisoned = 502, Regeneration = 503 }
    H.setPet(copyPet())
    H.chat("/tbx pet on")
    H.advance(1)
    local a, b, c, d = icon(1), icon(2), icon(3), icon(4)
    t.eq(a.tex, 502, "the debuff first")
    t.eq(a.border, 2, "outlined")
    t.ok(a.tip:find("Poisoned\nDebuff\nUnder a minute left", 1, true), a.tip)
    t.eq(b.tex, 503, "then the soonest to end")
    t.eq(b.border, 0)
    t.eq(c.tex, 501)
    t.ok(d ~= nil, "the lasting one last")
    t.eq(icon(5), nil)
    t.ok(frame():Find("pe_fx_1").children[1].visible ~= false)
    t.ok(frame():Find("pe_fx_4").children[1].visible == false, "no icon for it: the slot's dark box only")
  end)

  t.test("a click dismisses a pet command (API 49); another effect says it can't", function()
    withApi(49, function()
      H.boot()
      H.setPet(copyPet())
      H.chat("/tbx pet on")
      H.advance(1)
      t.ok(icon(3).tip:find("Click to dismiss", 1, true), "Pet Speed's tooltip says so: " .. icon(3).tip)
      t.no(icon(2).tip:find("Click to dismiss", 1, true), "Regeneration's doesn't")
      H.clearLogs()
      clickIcon(2)
      t.ok(H.logged("Regeneration can't be dismissed"), H.lastLog())
      t.eq(H.S.petDismissed, nil)
      clickIcon(3)
      t.eq(H.S.petDismissed[1], "Pet Speed", "dismissed")
      local names = {}
      for j = 1, 4 do
        local ic = icon(j)
        if ic then names[#names + 1] = ic.tip:match("^[^\n]+") end
      end
      t.eq(table.concat(names, ","), "Poisoned,Regeneration,Aura", "read again at once: it's gone")
    end)
  end)

  t.test("before API 49 a click does nothing and no tooltip offers it", function()
    H.boot()
    H.setPet(copyPet())
    H.chat("/tbx pet on")
    H.advance(1)
    t.no(icon(3).tip:find("Click to dismiss", 1, true))
    H.clearLogs()
    clickIcon(3)
    t.eq(#H.S.pet.buffs, 4, "nothing dismissed")
    t.eq(#H.logs(), 0, "and nothing said")
  end)

  t.test("only during combat; and while settings are open, shown to place it", function()
    H.boot()
    H.setPet(copyPet())
    H.chat("/tbx pet on")
    H.chat("/tbx pet combat on")
    H.advance(1)
    t.no(shown(), "out of combat")
    H.setCombat(true)
    H.advance(1)
    t.ok(shown(), "in combat")
    H.setCombat(false)
    H.setPet(nil)
    H.advance(Toolbox.BuffBar.COMBAT_LINGER + 2)
    t.no(shown())
    H.chat("/tbx config")
    H.advance(1)
    t.ok(shown(), "settings open: to place it")
    t.eq(frame():Find("pe_name").text, PE().HINT)
  end)

  t.test("settings: the Health bars page's Pet section, icon size and shade, the position row", function()
    H.boot()
    H.setPet(copyPet())
    H.chat("/tbx config")
    t.eq(H.config():Find("pe_combat").enabled, false, "greyed out while off")
    H.change("toolbox_config", "pe_show", true)
    t.eq(PE().GetShow(), true)
    t.eq(H.config():Find("pe_combat").enabled, true)
    H.advance(1)
    local w = frame().width
    H.change("toolbox_config", "pe_size", 48)
    H.advance(1)
    t.eq(PE().GetSize(), 48)
    t.eq(H.saved("pet").size, 48)
    t.eq(frame():Find("pe_fxi_1").width, 48, "rebuilt at the new size")
    t.ok(frame().width >= w)
    H.change("toolbox_config", "pe_shade", 30)
    t.eq(H.saved("pet").shade, 30)
    t.ok(H.config():Find("pet_pos"), "a Position row")
    H.click("toolbox_config", "pet_right")
    H.advance(1)
    t.eq(H.saved("pet").x, PE().HOME[1] + 10)
  end)

  t.test("the command: size, move, debug", function()
    withApi(49, function()
      H.boot()
      H.setPet(copyPet())
      H.clearLogs()
      H.chat("/tbx pet")
      t.ok(H.logged("Pet strip: on"), H.lastLog())
      H.chat("/tbx pet size 99")
      t.eq(PE().GetSize(), PE().SIZE_MAX, "kept within its range")
      H.chat("/tbx pet move 300 200")
      H.advance(1)
      t.eq(H.saved("pet").x, 300)
      H.clearLogs()
      H.chat("/tbx pet debug")
      t.ok(H.logged('"kitty\\n<Tester>": health 300 / 400'), table.concat(H.logs(), " | "))
      t.ok(H.logged("Pet Speed %(id 11%), 500 s left, icon %-1, can dismiss true"), table.concat(H.logs(), " | "))
      H.chat("/tbx pet off")
      t.eq(PE().GetShow(), false)
    end)
  end)

  t.test("reads are paced: the effects once a second, nothing while off", function()
    H.boot()
    H.setPet(copyPet())
    H.advance(3)
    t.eq(H.S.petBuffReads or 0, 0, "off: no reads")
    H.chat("/tbx pet on")
    local before = H.S.petBuffReads or 0
    H.advance(4)
    local n = (H.S.petBuffReads or 0) - before
    t.ok(n >= 3 and n <= 5, "about one a second: " .. n)
  end)
end
