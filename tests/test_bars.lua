-- Bar styles (owner, 2026-12-04): a picture of shading over the health bars, the target's and the pet's
-- (T.Window.LOOKS, Settings, General: Bar style; /toolbox bars <style>).
local H = require("harness")

return function(t)
  local W = function() return Toolbox.Window end
  local function boot()
    H.boot()
    H.S.files["toolbox/bars.png"] = true          -- read only once a style other than Flat is chosen
  end
  -- The parent of an element (the harness keeps it).
  local function slotOf(bar) return bar and H.parentOf(bar) end
  local function picIn(slot)
    for _, c in ipairs(slot and slot.children or {}) do
      if c.kind == "Image" then return c end
    end
    return nil
  end

  t.test("flat by default: the health bars are plain bars", function()
    boot()
    t.eq(W().GetLook(), "flat")
    t.eq(W().LookInUse(), nil)
    H.chat("/tbx vitals")
    H.advance(1)
    local bar = H.vitals():Find("health_bar")
    t.eq(bar.kind, "Bar")
    t.eq(picIn(slotOf(bar)), nil, "no picture")
  end)

  t.test("the General page's Bar style: a slot holding the bar and its picture, the bar still filling", function()
    boot()
    H.S.stats = {
      { name = "CurrentHealth", label = "Current Health", value = 943 }, { name = "Health", value = 942.23 },
      { name = "CurrentFocus", label = "Current Focus", value = 700 }, { name = "Focus", value = 700 },
    }
    H.chat("/tbx vitals")
    H.advance(1)
    local flatW = Toolbox.Vitals.ContentSize()
    H.chat("/tbx config")
    H.change("toolbox_config", "bar_look", "Glossy")
    t.eq(W().GetLook(), "glossy")
    t.eq(H.saved("window").look, "glossy", "saved with the General settings")
    H.advance(1)
    local bar = H.vitals():Find("health_bar")
    local slot = slotOf(bar)
    t.eq(slot.kind, "Column", "the slot")
    local pic = picIn(slot)
    t.ok(pic, "the picture over the bar")
    t.eq(pic.style.marginTop, -bar.style.height, "pulled up over the bar")
    t.eq(slot.style.width, bar.style.width + 2 * W().LOOK_EDGE)
    t.eq(bar.style.borderRadius, W().LOOK_RADIUS)
    t.eq(Toolbox.Vitals.ContentSize(), flatW + 2 * W().LOOK_EDGE, "the strip makes room for the slot")
    -- the picture: the glossy band, a uv as wide as the bar's proportions (a hair more)
    local m = Toolbox.Vitals.Metrics()
    local uv = W().LookUV("glossy", m.barW, m.barH)
    t.eq(pic.uv[1], uv[1])
    t.near(pic.uv[3], m.barW / m.barH * 16 / 1024 * W().LOOK_BIAS)
    -- the bar still fills and recolors (the low flash) on its own
    H.S.char.hp = 300
    H.advance(1)
    t.near(H.vitals():Find("health_bar").value, 300 / 942)
    -- another look: the strip rebuilt with its band
    H.chat("/tbx bars raised")
    t.ok(H.logged("Bar style set to Raised"), H.lastLog())
    H.advance(1)
    pic = picIn(slotOf(H.vitals():Find("health_bar")))
    t.eq(pic.uv[2], W().LookUV("raised", m.barW, m.barH)[2])
    -- back to flat: plain bars again
    H.change("toolbox_config", "bar_look", "Flat")
    H.advance(1)
    t.eq(picIn(slotOf(H.vitals():Find("health_bar"))), nil)
    t.eq(Toolbox.Vitals.ContentSize(), flatW)
  end)

  t.test("kept across a reload, shown in the settings", function()
    boot()
    H.chat("/tbx bars soft")
    H.reload()
    t.eq(W().GetLook(), "soft")
    H.chat("/tbx config")
    t.eq(H.config():Find("bar_look").value, "Soft")
  end)

  t.test("without its picture the bars stay flat, and the command says so", function()
    H.boot()                                       -- no toolbox/bars.png
    H.chat("/tbx vitals")
    H.chat("/tbx bars glass")
    t.ok(H.logged("didn't load, so the bars stay flat"), H.lastLog())
    H.advance(1)
    t.eq(picIn(slotOf(H.vitals():Find("health_bar"))), nil)
  end)

  t.test("a bad style name is refused; none shows the current one", function()
    boot()
    H.chat("/tbx bars shiny")
    t.ok(H.logged("must be one of: flat, glossy, glass, soft, satin, raised, sunken"), H.lastLog())
    t.eq(W().GetLook(), "flat")
    H.chat("/tbx bars")
    t.ok(H.logged("Bar style is Flat"), H.lastLog())
  end)

  t.test("the target's bars: in their slots, focus hidden with its slot, mirrored filling from the right", function()
    boot()
    H.chat("/tbx bars glossy")
    H.chat("/tbx target on")
    H.setTarget({ id = 9, name = "Wolf", hp = 50, maxHp = 100, effects = {} })
    H.advance(1)
    local health = H.targetRow():Find("target_health")
    t.ok(picIn(slotOf(health)), "a picture over the target's health")
    t.near(health.value, 0.5)
    local focusSlot = slotOf(H.targetRow():Find("target_focus"))
    t.eq(focusSlot.visible, false, "no focus: its slot hides")
    H.setTarget({ id = 8, name = "Mage", hp = 500, maxHp = 500, focus = 200, maxFocus = 400, effects = {} })
    H.advance(1)
    t.eq(slotOf(H.targetRow():Find("target_focus")).visible, true)
    t.near(H.targetRow():Find("target_focus").value, 0.5)
    -- mirrored beside the health bars, in the Toolbelt: the bar turned, its picture not, the rows level
    H.chat("/tbx buffs")
    H.chat("/tbx vitals")
    H.chat("/tbx vitals glue on")
    H.chat("/tbx target place left")
    H.advance(1)
    local row = H.targetRow()
    local mirrored = row:Find("target_health")
    t.eq(mirrored.style.rotate, 180, "a mirror of your bars")
    t.eq(mirrored.style.width, Toolbox.Vitals.Metrics().barW)
    t.ok(picIn(slotOf(mirrored)), "its picture")
    t.eq(picIn(slotOf(mirrored)).rotation, nil, "the shading stays the right way up")
    t.ok(H.hud():Find("health_bar"), "your bars beside it")
    t.ok(picIn(slotOf(H.hud():Find("health_bar"))), "with theirs")
  end)

  t.test("the pet's bar", function()
    boot()
    H.chat("/tbx bars sunken")
    H.chat("/tbx pet on")
    H.setPet({ name = "kitty\n<Tester>", hp = 300, maxHp = 400, buffs = {} })
    H.advance(1)
    local bar = H.S.frames.toolbox_pet:Find("pe_hp")
    t.ok(picIn(slotOf(bar)), "a picture over the pet's health")
    t.near(bar.value, 0.75)
  end)

  t.test("on the Health bars page too, kept in step with General's", function()
    boot()
    H.chat("/tbx config")
    H.change("toolbox_config", "vitals_bar_look", "Satin")
    t.eq(W().GetLook(), "satin")
    t.eq(H.config():Find("bar_look").value, "Satin", "General's shows it")
    H.change("toolbox_config", "bar_look", "Glass")
    t.eq(H.config():Find("vitals_bar_look").value, "Glass", "and the other way")
    -- short choices: at least W.CHOICES_MIN wide (in game, 79 px showed the choice one letter a line)
    t.eq(H.config():Find("bar_look").style.minWidth, W().CHOICES_MIN)
    t.eq(H.config():Find("vitals_bar_look").style.minWidth, W().CHOICES_MIN)
  end)

  t.test("the search finds Bar style", function()
    boot()
    local hits = Toolbox.Config.SearchMatches("bar style")
    t.ok(#hits > 0, "found")
  end)
end
