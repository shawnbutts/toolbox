-- Gluing the health & focus bars to the buff bar: one HUD strip.
local H = require("harness")

return function(t)
  local Hud = function() return Toolbox.Hud end

  local function gluedWithBoth()
    H.boot()
    H.chat("/tbx buffs")
    H.chat("/tbx vitals")
    H.chat("/tbx vitals glue on")
    H.advance(1)
  end

  t.test("unglued: two strips, as before", function()
    H.boot()
    H.chat("/tbx buffs")
    H.chat("/tbx vitals")
    t.ok(H.frame() and H.vitals(), "two strips")
    t.eq(H.hud(), nil)
  end)

  t.test("glued: one strip, health & focus on the left, buffs on the right", function()
    gluedWithBoth()
    t.eq(H.frame(), nil, "the buff strip is gone")
    t.eq(H.vitals(), nil, "the vitals strip is gone")
    local hud = H.hud()
    t.ok(hud and hud.visible, "one shared strip")
    local parts = hud.children[1].children
    t.eq(parts[1].id, "vitals", "health & focus first")
    t.eq(parts[2].id, "buffbar", "then the buffs")
    t.eq(hud.children[1].style.paddingLeft, Toolbox.Window.GRIP, "clear of the grip")
    local vw, vh = Toolbox.Vitals.ContentSize()
    local bw, bh = Toolbox.BuffBar.ContentSize()
    t.eq(hud.width, Toolbox.Window.GRIP + vw + Hud().GAP + bw + Hud().PAD)
    t.eq(hud.height, math.max(vh, bh) + Hud().PAD)
    t.eq(parts[2].style.marginLeft, Hud().GAP)
  end)

  -- API 58: the grip's room only while the HUD is unlocked (Hud.Grip), set in place on a change.
  local function withApi58(fn)
    H.apiVersion = 58
    local ok, err = pcall(fn)
    H.apiVersion = nil
    if not ok then error(err, 0) end
  end

  t.test("the HUD's lock set from Toolbox (API 61): HUD layout's button and /toolbox lock, on a gesture", function()
    H.boot()
    H.chat("/tbx lock")
    t.ok(H.logged("needs a newer game client %(Lua API 61%)"), H.lastLog())
    H.chat("/tbx config")
    t.eq(H.configRaw():Find("hud_lock"), nil, "no button on an older client")
    H.apiVersion = 61
    local ok, err = pcall(function()
      H.boot()
      gluedWithBoth()
      t.eq(H.hud().children[1].style.paddingLeft, 0, "locked: no grip room")
      H.chat("/tbx lock off")
      t.ok(H.logged("^HUD unlocked"), H.lastLog())
      t.eq(H.S.hudUnlocked, true)
      t.ok(H.hud().children[1].style.paddingLeft > 0, "the grip's room, in place")
      H.chat("/tbx config")
      local b = H.config():Find("hud_lock")
      t.eq(b.text, "Lock the HUD (hide the grips)")
      H.click("toolbox_config", "hud_lock")
      t.eq(H.S.hudUnlocked, false, "the button flips it")
      t.eq(H.config():Find("hud_lock").text, "Unlock the HUD (show the grips)", "the button follows")
      H.chat("/tbx lock on")
      t.ok(H.logged("^HUD locked"), "already so: fine")
      t.eq(Toolbox.Hud.SetLocked(false), false, "not from a timer or a callback")
      t.ok(H.logged("only from a click or a typed command"), H.lastLog())
    end)
    H.apiVersion = nil
    if not ok then error(err, 0) end
  end)

  t.test("HUD locked (API 58): no room for the grip, on the Toolbelt and an own strip", function()
    withApi58(function()
      gluedWithBoth()
      H.chat("/tbx combat")                            -- an own strip too
      local hud = H.hud()
      t.eq(hud.children[1].style.paddingLeft, 0, "the Toolbelt starts at its edge")
      local vw = Toolbox.Vitals.ContentSize()
      local bw = Toolbox.BuffBar.ContentSize()
      t.eq(hud.width, vw + Hud().GAP + bw + Hud().PAD, "no grip in the width")
      t.eq(H.combatHud().children[1].style.paddingLeft, 0, "the combat strip too")
    end)
  end)

  t.test("HUD unlocked and locked again (API 58): the grip's room comes and goes in place", function()
    withApi58(function()
      gluedWithBoth()
      H.chat("/tbx combat")
      local w0, cw0 = H.hud().width, H.combatHud().width
      local made, frame = H.S.created, H.hud()
      H.hudLock(false)
      t.eq(H.hud(), frame, "the same strip")
      t.eq(H.S.created, made, "nothing rebuilt")
      t.eq(H.hud().children[1].style.paddingLeft, Toolbox.Window.GRIP, "room for the grip")
      t.eq(H.hud().width, w0 + Toolbox.Window.GRIP, "wider by the grip")
      t.eq(H.combatHud().children[1].style.paddingLeft, Toolbox.Window.GRIP)
      t.eq(H.combatHud().width, cw0 + Toolbox.Window.GRIP)
      H.hudLock(true)
      t.eq(H.hud().children[1].style.paddingLeft, 0)
      t.eq(H.hud().width, w0, "back as it was")
      t.eq(H.combatHud().width, cw0)
    end)
  end)

  t.test("a lock change keeps the contents still (API 58): the frame moves, the right edge stays", function()
    withApi58(function()
      H.boot()
      H.chat("/tbx buffs")
      H.chat("/tbx buffs move 500 60")
      local f = H.frame()
      t.eq(f.x, 500 + Toolbox.Window.GRIP, "locked: the frame stands the grip's width right of its place")
      H.advance(1)
      t.eq(H.saved("buffbar").x, 500, "the place is saved, not the frame's x")
      local right = f.x + f.width
      H.hudLock(false)
      t.eq(f.x, 500, "unlocked: at its place, the grip's room on its left")
      t.eq(f.x + f.width, right, "the right edge didn't move")
      H.advance(1)
      t.eq(H.saved("buffbar").x, 500, "the place unchanged")
      H.hudLock(true)
      t.eq(f.x, 500 + Toolbox.Window.GRIP)
      t.eq(f.x + f.width, right)
      H.clearLogs()
      H.chat("/tbx buffs move")
      t.ok(H.logged("at 500, 60"), "the place told: " .. H.lastLog())
    end)
  end)

  t.test("a strip against the screen's left edge sits flush there while locked (API 58)", function()
    withApi58(function()
      H.boot()
      H.chat("/tbx buffs")
      H.chat("/tbx buffs move 0 60")
      t.eq(H.frame().x, 0, "locked: flush")
      H.hudLock(false)
      t.eq(H.frame().x, 0, "unlocked: the grip's room inside it")
      H.advance(1)
      t.eq(H.saved("buffbar").x, 0)
    end)
  end)

  t.test("a strip dragged while unlocked keeps its place across a lock and a restart (API 58)", function()
    withApi58(function()
      H.boot()
      H.chat("/tbx buffs")
      H.hudLock(false)
      H.frame().x, H.frame().y = 300, 200          -- the player drags it by its grip
      H.advance(1)
      t.eq(H.saved("buffbar").x, 300)
      H.hudLock(true)
      t.eq(H.frame().x, 300 + Toolbox.Window.GRIP)
      H.advance(1)
      t.eq(H.saved("buffbar").x, 300, "the same place")
      H.reload()
      t.eq(H.frame().x, 300 + Toolbox.Window.GRIP, "built where it was, locked")
    end)
  end)

  t.test("HUD unlocked at start (API 58), and a rebuild keeps what the lock says", function()
    withApi58(function()
      gluedWithBoth()
      H.S.hudUnlocked = true                           -- unlocked while Toolbox wasn't running
      H.reload()
      t.eq(H.hud().children[1].style.paddingLeft, Toolbox.Window.GRIP, "read at start")
      H.hudLock(true)
      H.chat("/tbx vitals glue off")                   -- a full rebuild
      H.advance(1)
      t.eq(H.frame().children[1].style.paddingLeft, 0, "built without the room")
      t.eq(H.vitals().children[1].style.paddingLeft, 0)
    end)
  end)

  t.test("the Toolbelt's target row above the columns follows the lock (API 58)", function()
    withApi58(function()
      gluedWithBoth()
      H.chat("/tbx target on")
      H.setTarget{ id = 7, name = "Wolf", hp = 50, maxHp = 100 }
      local content = H.hud().children[1].children[1]
      t.eq(content.id, "target", "the target's part, above the columns")
      t.eq(content.style.marginLeft, 0, "locked: at the edge")
      H.hudLock(false)
      t.eq(content.style.marginLeft, Toolbox.Window.GRIP, "unlocked: clear of the grip")
      t.eq(content.style.marginBottom, Hud().GAP, "its gap kept")
    end)
  end)

  t.test("glued strip grows with buffs and fits whichever parts are shown", function()
    gluedWithBoth()
    local w0 = H.hud().width
    H.addBuffs({ { name = "A", remaining = 60, icon = 1 }, { name = "B", remaining = 60, icon = 2 } })
    H.advance(0.5, 0.5)
    t.ok(H.hud().width > w0, "wider with more buffs")
    t.eq(#H.slots("buffs"), 2, "icons still fill in")
    H.chat("/tbx vitals")                              -- hide health & focus
    local bw = Toolbox.BuffBar.ContentSize()
    t.eq(H.hud().width, Toolbox.Window.GRIP + bw + Hud().PAD, "buffs only")
    t.eq(H.hud().children[1].children[1].visible, false)
    t.eq(H.hud().children[1].children[2].style.marginLeft, 0, "no gap before the first shown part")
    H.chat("/tbx buffs")                               -- hide buffs too
    t.eq(H.hud().visible, false, "nothing shown: the strip hides")
    H.chat("/tbx vitals")
    t.eq(H.hud().visible, true)
  end)

  t.test("either section's move commands and buttons move the whole HUD", function()
    gluedWithBoth()
    H.chat("/tbx buffs move 500 60")
    t.eq(H.hud().x, 500)
    H.chat("/tbx vitals move 300 70")
    t.eq(H.hud().x, 300)
    t.eq(H.hud().y, 70)
    H.chat("/tbx config")
    H.click("toolbox_config", "buff_right")
    t.eq(H.hud().x, 310)
    H.click("toolbox_config", "vitals_reset")
    t.eq(H.hud().x, Hud().GLUED_HOME[1])
  end)

  t.test("the glued position is remembered; each strip keeps its own when unglued", function()
    H.boot()
    H.chat("/tbx buffs")
    H.chat("/tbx vitals")
    H.chat("/tbx buffs move 900 40")
    H.chat("/tbx vitals move 100 500")
    H.advance(1)
    H.chat("/tbx vitals glue on")
    H.chat("/tbx buffs move 640 200")
    H.advance(1)
    H.reload()
    t.eq(Hud().IsGlued(), true, "glue remembered")
    t.eq(H.hud().x, 640)
    t.eq(H.hud().y, 200)
    H.chat("/tbx vitals glue off")
    t.eq(H.hud(), nil)
    t.eq(H.frame().x, 900, "the buff bar back where it was")
    t.eq(H.vitals().x, 100, "the vitals too")
    t.eq(H.vitals().y, 500)
  end)

  t.test("glued: sweeps, alerts, flashing and resizing still work", function()
    gluedWithBoth()
    H.S.files["toolbox_buff_expiring.ogg"] = true
    H.reload()
    H.advance(Toolbox.BuffBar.SETTLE)    -- a buff added next counts as cast
    H.chat("/tbx buffalert 5")
    H.addBuffs({ { name = "Ward", remaining = 12, icon = 9 } })
    H.advance(8, 0.5)
    t.eq(H.playedNames(), "toolbox_buff_expiring")
    t.ok(H.slots("buffs")[1].children[2]:SweepNow() ~= nil, "the sweep shows")
    local w = H.hud().width
    H.chat("/tbx vitals size 200")
    t.ok(H.hud().width > w, "a bigger vitals part widens the shared strip")
    H.chat("/tbx vitals flash test")
    local seen = {}
    for _ = 1, 10 do
      H.advance(0.2, 0.2)
      seen[H.hud():Find("health_bar").color] = true
    end
    t.ok(seen[Toolbox.Vitals.FLASH_COLOR], "flashes inside the shared strip")
  end)

  t.test("settings checkbox and chat for glue", function()
    H.boot()
    H.chat("/tbx config")
    H.change("toolbox_config", "toolbelt_vitals", "In Toolbelt")
    t.eq(Hud().IsGlued(), true)
    H.clearLogs()
    H.chat("/tbx vitals glue")
    t.ok(H.logged("in the Toolbelt"))
    H.chat("/tbx vitals glue off")
    t.eq(H.config():Find("toolbelt_vitals").value, "Own strip", "the dropdown follows the command")
    H.clearLogs()
    H.chat("/tbx vitals glue maybe")
    t.ok(H.logged("glue on|off"))
  end)

  t.test("a strip that fails to build is reported and doesn't stop the others", function()
    H.boot()
    H.chat("/tbx buffs")
    H.chat("/tbx vitals")
    H.chat("/tbx combat")
    local real = Toolbox.Combat.BuildContent
    Toolbox.Combat.BuildContent = function() error("boom") end
    H.clearLogs()
    H.call(Toolbox.Hud.Build)                          -- as from a callback
    Toolbox.Combat.BuildContent = real
    t.ok(H.logged("Couldn't build the combat HUD: .*boom"), H.lastLog())
    t.eq(H.frame().visible, true, "the buff bar still shows")
    t.eq(H.vitals().visible, true, "the vitals still show")
    H.clearLogs()
    H.chat("/tbx combat debug")
    t.ok(H.logged("combat: shown setting true; build error: .*boom; content missing; no strip"), H.lastLog())
  end)

  t.test("/tbx combat debug describes a working strip", function()
    H.boot()
    H.chat("/tbx combat")
    H.clearLogs()
    H.chat("/tbx combat debug")
    t.ok(H.logged("^combat: shown setting true; content built; strip own, visible true, size %d+ x %d+, at 40, 380"),
      H.lastLog())
  end)

  t.test("a strip that hits the creation cap at start-up is built again a moment later, quietly", function()
    local burst = H.CREATE_BURST
    H.CREATE_BURST = 250                         -- a tighter budget than a real start-up needs
    local ok, err = pcall(function()
      H.boot()
      H.chat("/tbx buffs")
      H.chat("/tbx vitals")
      H.chat("/tbx combat")
      H.chat("/tbx notify via hud")
      H.clearLogs()
      H.S.createBucket.tokens = 0                -- as if start-up had just used up the budget
      H.reload()
      t.no(H.logged("Couldn't build"), "no error in chat for the cap")
      H.advance(Toolbox.Hud.RETRY_DELAY * 2 + 1)
      t.ok(H.frame(), "the buff bar strip")
      t.ok(H.vitals(), "the health bars strip")
      t.ok(H.combatHud(), "the combat strip")
      t.ok(H.nhud(), "the notification HUD")
      t.no(H.logged("Couldn't build"), "still quiet")
    end)
    H.CREATE_BURST = burst
    if not ok then error(err, 0) end
  end)

  -- rebuilds never leave a module holding destroyed elements ---------------------

  -- Every glue / on / off change, with buffs and a consumable running, then ticks: nothing may touch
  -- an element the rebuild destroyed ("this Row was destroyed", reported 2026-09-29).
  local SEQUENCES = {
    { "/tbx buffs", "/tbx consumables glue on", "/tbx consumables bar off" },
    { "/tbx buffs", "/tbx consumables bar off", "/tbx consumables bar on", "/tbx consumables glue on" },
    { "/tbx buffs", "/tbx consumables glue on", "/tbx gear glue on", "/tbx buffs", "/tbx buffs" },
    { "/tbx buffs", "/tbx vitals", "/tbx vitals glue on", "/tbx consumables glue on", "/tbx vitals glue off",
      "/tbx consumables bar off" },
    { "/tbx buffs", "/tbx gear glue on", "/tbx gear bar off", "/tbx gear bar on", "/tbx gear glue off" },
    { "/tbx combat", "/tbx notify via hud", "/tbx xp", "/tbx xp hud", "/tbx vitals", "/tbx vitals glue on",
      "/tbx xp window", "/tbx combat" },
  }
  for n, seq in ipairs(SEQUENCES) do
    t.test("rebuilds leave no destroyed elements behind (sequence " .. n .. ")", function()
      H.boot()
      H.S.durationMode = "remaining"
      H.setGear{ { name = "Sword", durability = 5, maxDurability = 100 } }
      H.addBuffs({ { name = "RuneFood_Pie", remaining = 2700, total = 14544, icon = 46 },
                   { name = "Light", remaining = 100, total = 127, icon = 5 } })
      H.advance(2)
      for _, cmd in ipairs(seq) do
        H.chat(cmd)
        H.advance(1.5, 0.5)
      end
      H.advance(12)
      t.no(H.logged("destroyed"), "no chat error")
    end)
  end

  t.test("strips that fail at the creation cap mid-rebuild don't break the updates meanwhile", function()
    H.boot()
    H.S.durationMode = "remaining"
    for _, c in ipairs({ "/tbx buffs", "/tbx vitals", "/tbx combat", "/tbx notify via hud" }) do H.chat(c) end
    H.addBuffs({ { name = "RuneFood_Pie", remaining = 2700, total = 14544, icon = 46 },
                 { name = "Light", remaining = 100, total = 127, icon = 5 } })
    H.advance(2)
    H.S.createBucket.tokens = 20                         -- the next rebuild runs out part way
    H.call(function() Toolbox.Hud.Build() end)
    H.advance(Toolbox.Hud.RETRY_DELAY * (Toolbox.Hud.RETRY_MAX + 1) + 2, 0.5)   -- ticks while it retries
    t.no(H.logged("destroyed"))
    t.ok(H.frame() and H.frame().visible, "the buff bar is back")
    t.eq(#H.slots("buffs"), 1, "with its buff")
  end)

  -- Review 66: a strip whose build ran out part way, or whose frame the cap refused, kept its elements alive
  -- (a half-built buff block 90, a whole consumables bar 140), counting against the 2,000 for the session.
  t.test("the creation cap part way through a strip leaves no elements alive outside a window or strip", function()
    local function placed()
      local n = 0
      local function walk(e) n = n + 1 for _, c in ipairs(e.children or {}) do walk(c) end end
      for _, f in pairs(H.S.frames) do if not f.destroyed then walk(f) end end
      for _, w in pairs(H.S.windows) do if not w.destroyed then walk(w) end end
      return n
    end
    for _, tokens in ipairs({ 5, 30, 60, 100, 130, 160, 200, 230, 270, 300, 340 }) do
      H.boot()
      for _, c in ipairs({ "/tbx buffs", "/tbx vitals", "/tbx combat", "/tbx notify via hud", "/tbx buffs block on",
                           "/tbx skills on", "/tbx target on", "/tbx gear bar on" }) do
        H.chat(c)
      end
      H.advance(2)
      H.S.createBucket.tokens = tokens
      H.call(function() Toolbox.Hud.Build() end)
      H.advance(Toolbox.Hud.RETRY_DELAY * (Toolbox.Hud.RETRY_MAX + 1) + 2, 0.5)
      t.eq(H.S.live, placed(), "every live element placed, the build starting with " .. tokens)
    end
  end)

  -- Review 74: a Docs topic the creation cap stopped part way kept what it had made alive, and its chat line asks the
  -- player to pick it again; so did every window's build and the pickers inside them. Each is tried with the cap
  -- nearly reached, then again with room: nothing left over, and the second try shows it.
  t.test("a window or a view the creation cap stops leaves no elements alive, and a later try shows it", function()
    local function placed()
      local n = 0
      local function walk(e) n = n + 1 for _, c in ipairs(e.children or {}) do walk(c) end end
      for _, f in pairs(H.S.frames) do if not f.destroyed then walk(f) end end
      for _, w in pairs(H.S.windows) do if not w.destroyed then walk(w) end end
      return n
    end
    local function open(id) return H.S.windows[id] ~= nil and not H.S.windows[id].destroyed end
    local function topic(n) return function() Toolbox.Docs.ShowTopic(Toolbox.Docs.Topics()[n]) end end
    local cases = {
      -- (the functions behind the commands: a typed command refills the harness's creation budget; the XP, Today and
      -- Loot Tracker windows are built at the start: their form switch builds them again)
      { "XP window", function() Toolbox.Compact.SetCompact(true) end, "toolbox_compact", nil,
        function() Toolbox.Compact.Toggle() end },
      { "XP Detailed", function() Toolbox.Window.Toggle() end, "toolbox_xp" },
      { "Today", function() Toolbox.Daily.SetCompact(true) end, "toolbox_daily", nil,
        function() Toolbox.Daily.Toggle() end },
      { "Loot Tracker rows", function()
        local batch = {}
        for i = 1, 12 do batch[i] = { "Loot Thing " .. i .. " " .. ShroudTime, 1 } end
        H.items(batch)
        Toolbox.DailyDetail.Refresh(true)
      end, nil, function() H.chat("/tbx loot") end },
      { "Combat Detailed", function() Toolbox.Combat.Detail.Toggle() end, "toolbox_combat_detail" },
      { "Settings", function() Toolbox.Config.Toggle() end, "toolbox_config" },
      { "Docs", function() Toolbox.Docs.Toggle() end, "toolbox_docs" },
      { "a Docs topic", topic(3), nil, function() H.chat("/tbx docs") end },
      { "the commands topic", topic(#Toolbox.Docs.Topics()), nil, function() H.chat("/tbx docs") end },
      { "the version window", function() Toolbox.Docs.OpenVersion() end, "toolbox_version" },
      { "Notifications", function()
        local notice = { title = "Hi", text = "News" }
        Toolbox.Notify.DELIVERY.window({ { source = Toolbox.Notify.SOURCES[1], notice = notice } })
      end, "toolbox_notify" },
      { "Map overlays", function() Toolbox.Overlays.ToggleWindow() end, "toolbox_marks" },
      { "the planner", function() Toolbox.Planner.Open() end, "toolbox_planner" },
      { "a warning", function() Toolbox.Docs.Warn("Test", "A warning") end, "toolbox_warning" },
    }
    for _, c in ipairs(cases) do
      local name, fn, id, before, again = c[1], c[2], c[3], c[4], c[5] or c[2]   -- again: the retry
      for _, tokens in ipairs({ 1, 6, 20 }) do
        H.boot()
        if before then before() end
        H.advance(3)
        local gap = H.S.live - placed()
        H.S.createBucket.tokens, H.S.createBucket.at = tokens, ShroudTime   -- (no refill for time gone by)
        pcall(H.call, fn)
        t.eq(H.S.live - placed(), gap, name .. ", " .. tokens .. " tokens: every live element placed")
        if id and tokens == 1 then t.no(open(id), name .. ": refused at 1 token") end   -- (20 can be enough)
        H.advance(5)
        H.clearLogs()
        H.call(again)
        t.eq(H.S.live - placed(), gap, name .. ": every live element placed after the retry")
        if id then t.ok(open(id), name .. ": shown on a later try") end
        t.no(H.logged("right now"), name .. ": " .. tostring(H.lastLog()))
      end
    end
  end)
end

