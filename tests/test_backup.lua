-- Settings files and reset (Toolbox.Backup; /toolbox settings; settings: Backup & reset).
local H = require("harness")

return function(t)
  local B = function() return Toolbox.Backup end
  -- /lua reload as the game does it: the add-on is shut down (the windows write their positions), then loaded.
  local function reloadForReal()
    H.callback("ShroudOnDisableScript")
    H.reload()
  end

  -- Saved keys that a reset leaves alone: state, stats, histories, caches, learned data.
  local KEPT = { session = true, daily = true, buff_timers = true, buff_durations = true, skill_levels = true,
    notify_history = true, prices = true, welcomed = true, version_seen = true, guild_motd = true,
    settings_pending = true, loot_runs = true, skills_paused = true, map_overlays = true, recovery_index = true,
    ceiling_due = true, planner = true, farm = true }

  t.test("every saved key is a setting (reset clears it) or listed as kept", function()
    H.boot()
    local known = {}
    for _, k in ipairs(B().KEYS) do known[k] = true end
    for k in pairs(KEPT) do known[k] = true end
    local seen = 0
    local manifest = io.open(H.PACKAGE .. "/manifest.json"):read("*a")
    for file in manifest:gmatch('"([%w_]+%.lua)"') do
      local src = io.open(H.PACKAGE .. "/" .. file):read("*a")
      for _, pat in ipairs({ 'T%.Save%("([%w_]+)"', 'T%.Load%("([%w_]+)"', 'SavedVar%("([%w_]+)"' }) do
        for key in src:gmatch(pat) do
          seen = seen + 1
          t.ok(known[key], file .. " saves '" .. key .. "': add it to Backup.KEYS (reset clears it) or KEPT")
        end
      end
    end
    t.ok(seen >= 20, "the scan found the keys: " .. seen)
  end)

  t.test("/toolbox settings says where the files are and how to copy them back", function()
    H.boot()
    H.clearLogs()
    H.chat("/tbx settings")
    t.ok(H.logs()[1]:find("in /Users/tester/SotA/Lua/SavedVariables:", 1, true), H.logs()[1])
    t.ok(H.logged("^  toolbox%.Tester%.character%.json %(this character's settings"), H.logs()[2])
    t.ok(H.logged(" and toolbox%.account%.json %(shared by all your characters%)"))
    t.ok(H.logged("quit the game first"))
    H.S.luaPath = "C:\\Games\\SotA\\Lua\\"                    -- Windows, with a trailing separator
    H.reload()
    H.clearLogs()
    H.chat("/tbx settings")
    t.ok(H.logs()[1]:find("in C:\\Games\\SotA\\Lua\\SavedVariables:", 1, true), H.logs()[1])
  end)

  t.test("save now writes positions and settings to disk, ready to copy", function()
    H.boot()
    H.chat("/tbx xp")
    H.moveWindow("toolbox_compact", 300, 400)                -- tracked only once a second otherwise
    H.clearLogs()
    H.chat("/tbx settings save")
    t.ok(H.logged("^Saved: the files are up to date"), H.lastLog())
    local disk = H.S.disk["character:Tester"]
    t.eq(disk.compact.x, 300)
    t.eq(disk.compact.y, 400)
  end)

  t.test("reset: every setting and position to its default at the next start; stats and learned data stay", function()
    H.boot()
    H.chat("/tbx buffs")
    Toolbox.BuffBar.SetSize(24)
    H.chat("/tbx vitals size 200")
    H.goldChange(250)
    H.advance(Toolbox.flushSeconds)                  -- the day is stored with the flush
    local gold = H.saved("daily").gold
    t.ok(gold > 0)
    H.S.memory["character:Tester"].buff_durations = { v = 2, durations = { Light = 1200 } }
    H.setGuild("Guild", "Welcome, all")
    H.advance(5)
    local seen = H.saved("notify").sources.motd.seen
    t.ok(seen ~= nil)
    H.clearLogs()
    H.chat("/tbx settings reset")
    t.ok(H.logged("will go back to its default when Toolbox next starts"), H.lastLog())
    t.eq(Toolbox.BuffBar.GetSize(), 24, "nothing changes yet")
    reloadForReal()                                         -- the windows write their prefs at shutdown
    t.ok(H.logged("settings are back to their defaults"))
    t.eq(Toolbox.BuffBar.GetSize(), Toolbox.BuffBar.SIZE_DEFAULT)
    t.no(Toolbox.BuffBar.IsEnabled())
    t.eq(H.saved("vitals"), nil)
    t.eq(H.saved("daily").gold, gold, "today's stats kept")
    t.eq(H.saved("buff_durations").durations.Light, 1200)
    t.eq(H.saved("notify").sources.motd.seen, seen, "the guild message isn't shown again")
    t.eq(B().Pending(), nil, "done once")
    H.clearLogs()
    H.reload()
    t.no(H.logged("back to their defaults"), "not again")
  end)

  -- API 39 (owner, 2026-10-15): the game's own copy of a file before what could lose settings.
  t.test("the game's backups: before a reset, an import and a new version's first start",
    function()
    local CH = "character:Tester"
    H.boot()
    H.chat("/tbx vitals size 200")
    H.advance(Toolbox.flushSeconds + 1)
    H.chat("/tbx settings reset")
    H.clearLogs()
    reloadForReal()
    local kept = H.S.backups[CH]
    t.eq(#kept, 1, "one copy, of the character file")
    t.eq(kept[1].data.vitals.scale, 200, "the settings from before the reset")
    local named = kept[1].name:gsub("[%.%-]", "%%%0")
    t.ok(H.logged("back to their defaults%. A copy of the file from before was kept: " .. named), H.logs()[1])

    H.advance(61)                                    -- the game takes one a minute a file
    H.chat("/tbx settings export Raid")
    H.clearLogs()
    H.chat("/tbx settings import Raid")
    t.eq(#H.S.backups[CH], 2, "before the import")
    t.ok(H.logged("^Imported 'Raid'.*A copy of the file from before was kept: "), H.lastLog())

    H.boot({ account = { version_seen = "1.7.0", welcomed = true }, [CH] = { vitals = { scale = 150 } } })
    t.eq(#H.S.backups[CH], 1, "a new version: this character's file")
    t.eq(H.S.backups[CH][1].data.vitals.scale, 150)
    t.eq(#H.S.backups.account, 1, "and the account's")
    t.ok(H.logged("Copies of your saved files from before were kept in Lua/SavedVariables %(toolbox%.character"),
      H.lastLog())
    H.reload()
    t.eq(#H.S.backups[CH], 1, "only at the first start of it")
    H.boot()
    t.eq(H.S.backups[CH], nil, "the same version: none")
    H.firstBoot()
    t.eq(H.S.backups.account, nil, "a new install: nothing to keep")

    H.newCharacter = true                        -- (no character file yet: only the account's copied at the update)
    H.boot({ account = { version_seen = "1.7.0", welcomed = true } })
    H.newCharacter = nil
    H.clearLogs()
    H.S.backupAt[CH] = ShroudTime                -- the game copied the file a moment ago (its minute)
    H.chat("/tbx settings reset")
    t.ok(H.logged("cancel drops it%. The game kept no copy of the file first %(the game keeps one a minute"),
      "the game's reason said: " .. H.lastLog())
    H.clearLogs()
    reloadForReal()
    t.ok(H.logged("back to their defaults%.$"), "no copy named: " .. H.logs()[1])

    H.advance(61)
    H.clearLogs()
    H.chat("/tbx settings backup")
    t.ok(H.logged("^  character: true toolbox%."), "a copy made now: " .. table.concat(H.logs(), " | "))
    t.ok(H.logged("^    1 kept, newest first:$")
      and H.logged("^    toolbox%.character%.Tester%.json%.%d+%-%d+, 100 bytes$"),
      "the game's list: " .. table.concat(H.logs(), " | "))
    H.clearLogs()
    H.chat("/tbx settings backup")
    t.ok(H.logged("^  character: false rateLimited$"), "the raw answer: " .. table.concat(H.logs(), " | "))
  end)

  -- API 39 (owner, 2026-10-16): the game's backups take the recovery copies' place; older versions' copies go.
  t.test("no recovery copy is written or put back; older versions' copies go once, after a backup",
    function()
    local CH = "character:Tester"
    local copy = { v = 1, n = 3, when = "2026-10-15 10:00", keys = { vitals = { scale = 180 } } }
    local disk = {
      account = { version_seen = "1.8.0", welcomed = true, ["recovery:tester"] = copy, ["recovery:alt"] = copy,
        recovery_index = { v = 1, names = { "tester", "alt" }, legacy = true, ceiling = 200000, by = "alt" } },
      [CH] = { vitals = { scale = 150 }, save_mark = 3 },
    }
    H.boot(disk)
    t.eq(#H.S.backups.account, 1, "the new version's backup of the account file, holding the copies")
    t.ok(H.S.backups.account[1].data["recovery:alt"] ~= nil, "the copies are in it")
    t.eq(ShroudGetSavedVar("recovery:tester", "account"), nil, "this character's copy gone")
    t.eq(ShroudGetSavedVar("recovery:alt", "account"), nil, "and another character's, listed in the index")
    t.eq(ShroudGetSavedVar("recovery_index", "account"), nil, "the index goes, its learned bound with it")
    t.eq(ShroudGetSavedVar("save_mark"), nil, "the number goes")
    local _, room = Toolbox.FileUse("account")
    t.eq(room, Toolbox.FILE_MAX, "no room kept for 1.7.0's unlisted copies")
    H.chat("/tbx vitals size 120")
    H.advance(Toolbox.flushSeconds + 1)
    t.eq(ShroudGetSavedVar("recovery:tester", "account"), nil, "no copy written at the flush")
    t.eq(ShroudGetSavedVar("save_mark"), nil)

    -- A file without its number, a copy still there (no backup yet): left as it is, nothing put back.
    disk.account.version_seen = H.VERSION
    disk[CH] = { vitals = { scale = 150 } }
    H.boot(disk)
    t.eq(ShroudGetSavedVar("vitals").scale, 150, "nothing put back from the copy")
    t.ok(not H.logged("put back from Toolbox's copy"))
  end)

  t.test("older versions' copies: no account backup yet (the game's minute): they stay until there is one",
    function()
    H.boot()
    local copy = { v = 1, n = 3, when = "2026-10-15 10:00", keys = { vitals = { scale = 180 } } }
    ShroudSetSavedVar("recovery:tester", copy, "account")
    ShroudSetSavedVar("recovery_index", { v = 1, names = { "tester" } }, "account")
    ShroudFlushSavedVars()
    H.S.backupAt.account = ShroudTime          -- the game copied the account file a moment ago
    H.reload()
    t.ok(ShroudGetSavedVar("recovery:tester", "account") ~= nil, "no backup holding them: kept")
    H.advance(61)
    H.reload()
    t.eq(ShroudGetSavedVar("recovery:tester", "account"), nil, "once the game makes one")
    t.ok(H.S.backups.account[1].data["recovery:tester"] ~= nil, "the backup holds it")
    t.eq(H.call(Toolbox.Backup.DropRecovery), 0, "once")
  end)

  t.test("settings window: Back up now, and Restore (a second click) puts the settings back and re-reads them",
    function()
    local CH = "character:Tester"
    H.boot()
    H.chat("/tbx vitals size 200")
    H.chat("/tbx config")
    local cfg = H.config()
    t.eq(cfg:Find("bk_pick").choices[1], Toolbox.Config.RESTORE_NONE, "no copies yet")
    t.eq(cfg:Find("bk_restore").enabled, false)
    H.click("toolbox_config", "bk_now")
    t.ok(cfg:Find("backup_msg").text:find("^Kept a copy of this character's file: toolbox%."),
      cfg:Find("backup_msg").text)
    t.ok(H.logged("^Kept a copy of this character's file: toolbox%."), "said in chat too: " .. H.lastLog())
    t.eq(H.S.backups[CH][1].data.vitals.scale, 200, "written first, then copied")
    t.eq(#cfg:Find("bk_pick").choices, 1)
    t.eq(cfg:Find("bk_restore").enabled, true)
    H.click("toolbox_config", "bk_now")
    t.ok(cfg:Find("backup_msg").text:find("one a minute"), "the game's minute: " .. cfg:Find("backup_msg").text)

    H.chat("/tbx vitals size 120")
    H.chat("/tbx settings reset")                    -- a reset waiting, flushed: not in the copy from before
    t.eq(Toolbox.Vitals.GetScale(), 120)
    H.click("toolbox_config", "bk_restore")
    t.eq(Toolbox.Vitals.GetScale(), 120, "one click does nothing")
    t.ok(cfg:Find("backup_msg").text:find("Click Restore again"))
    H.click("toolbox_config", "bk_restore")
    t.eq(Toolbox.Vitals.GetScale(), 200, "the module reads the restored settings at once")
    t.eq(B().Pending(), nil, "no reset waiting")
    t.ok(cfg:Find("backup_msg").text:find("^Restored the settings and positions from 2026"),
      cfg:Find("backup_msg").text)
    t.ok(H.logged("^Restored the settings and positions from 2026"), "said in chat too: " .. H.lastLog())
    t.eq(H.S.backups[CH][1].data.vitals.scale, 120, "the file it replaced kept as a copy")
    t.eq(#H.config():Find("bk_pick").choices, 2, "listed")
    H.reload()
    t.eq(Toolbox.Vitals.GetScale(), 200, "and it stays")
    t.eq(B().Pending(), nil)
  end)

  t.test("a reset's own backup holds the request: restoring it doesn't reset again", function()
    H.boot()
    H.chat("/tbx vitals size 200")
    H.chat("/tbx settings reset")
    H.callback("ShroudOnDisableScript")
    H.reload()                                       -- the reset, its backup holding the request
    t.eq(Toolbox.Vitals.GetScale(), 100)
    H.advance(61)
    H.clearLogs()
    H.chat("/tbx settings backups")
    t.ok(H.logged("^  1%. 2026"), table.concat(H.logs(), " | "))
    H.chat("/tbx settings restore 1")
    t.ok(H.logged("^Restored this character's settings from the copy of 2026"), H.lastLog())
    t.eq(Toolbox.Vitals.GetScale(), 200, "the settings from before the reset")
    t.eq(B().Pending(), nil, "the request in the copy dropped")
    H.callback("ShroudOnDisableScript")
    H.reload()
    t.eq(Toolbox.Vitals.GetScale(), 200, "not reset again")
    H.clearLogs()
    H.chat("/tbx settings restore 1")
    t.ok(H.logged("^Couldn't restore: the game restores one a minute"), H.lastLog())
    H.chat("/tbx settings restore 9")
    t.ok(H.logged("^Which copy%?"), H.lastLog())
  end)

  -- Codex review 55: the reset's silence is for its own character, not another one logging in later.
  t.test("after a reset, another character without a menu saved still hears about it (55)", function()
    H.boot()
    H.chat("/tbx settings reset")
    H.clearLogs()
    reloadForReal()
    t.ok(not H.logged("^New: the menu"), "not for the character reset")
    H.logout()
    H.S.char.name = "Alt"
    H.callback("ShroudOnSceneLoaded", "Novia")
    H.advance(1)
    t.ok(H.logged("^New: the menu"), "the other character gets its first-use line: " .. table.concat(H.logs(), "\n"))
  end)

  -- Codex review 51: the reset's copy is made before the request is stored, so it holds the settings, not the reset.
  t.test("a reset's copy restored by hand (the file renamed back) brings the settings back and doesn't reset (51)",
    function()
    local CH = "character:Tester"
    H.boot()
    H.chat("/tbx vitals size 200")
    H.chat("/tbx settings reset")
    local copy = H.S.backups[CH][1].data
    t.eq(copy.vitals.scale, 200, "the copy holds the settings")
    t.eq(copy.settings_pending, nil, "and not the reset")
    H.clearLogs()
    reloadForReal()
    t.eq(Toolbox.Vitals.GetScale(), 100, "reset")
    t.ok(not H.logged("^New: the menu"), "the menu isn't announced as new after a reset")
    t.ok(H.logged("back to their defaults%. A copy of the file from before was kept: " .. H.S.backups[CH][1].name
      :gsub("[%.%-]", "%%%0")), "the copy named after the restart: " .. H.lastLog())
    H.S.disk[CH] = H.copy(copy)                      -- the player renames the copy back, the game closed
    H.restart()
    t.eq(Toolbox.Vitals.GetScale(), 200, "the settings are back")
    t.eq(B().Pending(), nil)
  end)

  t.test("Restore of a copy holding a reset: written at once, so a crash right after doesn't reset (51)", function()
    local CH = "character:Tester"
    H.boot()
    H.chat("/tbx vitals size 120")
    H.advance(Toolbox.flushSeconds + 1)
    H.S.backups[CH] = { { name = H.BackupName(CH),                   -- from a build that copied it at the start
      data = { vitals = { scale = 200 }, settings_pending = { kind = "reset" } } } }
    H.clearLogs()
    H.chat("/tbx settings restore 1")
    t.ok(H.logged("^Restored"), H.lastLog())
    t.eq(Toolbox.Vitals.GetScale(), 200)
    H.restart()                                      -- no shutdown save: only what's on disk
    t.eq(Toolbox.Vitals.GetScale(), 200, "not reset")
    t.eq(B().Pending(), nil)
  end)

  -- Codex review 52: the copy before an import holds the settings as they are, not the last flush's.
  t.test("an import's copy holds the settings changed since the last flush (52)", function()
    local CH = "character:Tester"
    H.boot()
    H.chat("/tbx vitals size 150")
    H.chat("/tbx settings export Raid")
    H.advance(61)
    H.chat("/tbx vitals size 200")                   -- not on disk yet
    H.chat("/tbx settings import Raid")
    t.eq(H.S.backups[CH][1].data.vitals.scale, 200, "the setting being replaced is in the copy")
    t.eq(Toolbox.Vitals.GetScale(), 150, "imported")
    H.advance(61)
    H.chat("/tbx vitals size 180")
    H.S.flushFails = true
    H.clearLogs()
    H.chat("/tbx settings import Raid")
    t.ok(H.logged("^Couldn't import: the game couldn't write this character's settings"), H.lastLog())
    t.eq(Toolbox.Vitals.GetScale(), 180, "nothing imported without a copy of what it replaces")
    H.S.flushFails = false
  end)

  -- Codex review 53: Back up now and Restore need the settings on disk first (the game copies the file on disk).
  t.test("a refused write: Back up now keeps no stale copy, Restore changes nothing (53)", function()
    local CH = "character:Tester"
    H.boot()
    H.chat("/tbx vitals size 120")
    H.advance(Toolbox.flushSeconds + 1)
    H.chat("/tbx config")
    H.click("toolbox_config", "bk_now")
    H.advance(61)
    H.chat("/tbx vitals size 200")
    H.S.flushFails = true
    H.click("toolbox_config", "bk_now")
    local msg = H.config():Find("backup_msg").text
    t.ok(msg:find("couldn't write the settings to disk first"), msg)
    t.eq(#H.S.backups[CH], 1, "no copy missing the settings")
    H.click("toolbox_config", "bk_restore")
    H.click("toolbox_config", "bk_restore")
    msg = H.config():Find("backup_msg").text
    t.ok(msg:find("^Couldn't restore: the game couldn't write the current settings"), msg)
    t.eq(Toolbox.Vitals.GetScale(), 200, "the settings in memory kept")
    t.eq(H.S.disk[CH].vitals.scale, 120, "and the file on disk")
    t.eq(H.S.restores, nil, "nothing restored")
    H.S.flushFails = false
  end)

  t.test("cancel drops a waiting reset", function()
    H.boot()
    H.chat("/tbx buffs")
    H.chat("/tbx settings reset")
    H.clearLogs()
    H.chat("/tbx settings")
    t.ok(H.logged("A reset is waiting: type /lua reload"))
    H.chat("/tbx settings cancel")
    t.ok(H.logged("Dropped the waiting reset"))
    reloadForReal()
    t.ok(Toolbox.BuffBar.IsEnabled(), "nothing was reset")
    H.clearLogs()
    H.chat("/tbx settings cancel")
    t.ok(H.logged("Nothing was waiting"))
  end)

  t.test("refusals are reported, not shown as done: save now, reset, cancel, and the reset itself", function()
    H.boot()
    H.S.flushFails = true
    H.clearLogs()
    H.chat("/tbx settings save")
    t.ok(H.logged("The game refused to write the files"), H.lastLog())
    H.clearLogs()
    H.chat("/tbx settings reset")
    t.ok(H.logged("^Couldn't ask for a reset: the game couldn't write the settings to disk first"), H.lastLog())
    t.eq(B().Pending(), nil, "no reset without a copy of what it clears")
    H.clearLogs()
    H.chat("/tbx settings cancel")
    t.ok(H.logged("The game couldn't write that to disk"), H.lastLog())
    H.S.flushFails = false
    H.S.saveRefused = true
    H.clearLogs()
    H.chat("/tbx settings reset")
    t.ok(H.logged("^Couldn't ask for a reset: the game refused to store the request"), H.lastLog())
    t.eq(B().Pending(), nil)
    H.S.saveRefused = false
    H.chat("/tbx buffs")
    H.chat("/tbx settings reset")
    H.callback("ShroudOnDisableScript")
    H.S.flushFails = true                              -- the reset happens, but can't be written
    H.clearLogs()
    H.reload()
    t.ok(H.logged("back to their defaults for now, but the game couldn't write them to disk"))
    t.no(Toolbox.BuffBar.IsEnabled(), "defaults in this session")
    H.S.flushFails = false
    H.chat("/tbx config")
    H.S.flushFails = true
    H.click("toolbox_config", "settings_reset")
    H.click("toolbox_config", "settings_reset")
    t.ok(H.config():Find("backup_msg").text:find("^Couldn't ask for a reset"), H.config():Find("backup_msg").text)
    H.click("toolbox_config", "backup_save")
    t.ok(H.config():Find("backup_msg").text:find("refused"), H.config():Find("backup_msg").text)
  end)

  t.test("settings window: where the files are, Save now; Reset takes a second click; Cancel", function()
    H.boot()
    H.chat("/tbx config")
    local cfg = H.config()
    t.ok(cfg:Find("backup_where").text:find("/Users/tester/SotA/Lua/SavedVariables", 1, true))
    H.click("toolbox_config", "backup_save")
    t.ok(cfg:Find("backup_msg").text:find("^Saved"))
    t.eq(cfg:Find("backup_cancel").enabled, false)
    H.click("toolbox_config", "settings_reset")
    t.eq(cfg:Find("settings_reset").text, "Click again to confirm")
    t.eq(B().Pending(), nil, "one click does nothing")
    H.advance(Toolbox.Config.CONFIRM_SECONDS + 1)
    t.eq(cfg:Find("settings_reset").text, "Reset all settings", "the confirmation runs out")
    H.click("toolbox_config", "settings_reset")
    H.click("toolbox_config", "settings_reset")
    t.eq(B().Pending().kind, "reset")
    t.eq(cfg:Find("backup_pending").visible, true)
    t.eq(cfg:Find("backup_cancel").enabled, true)
    t.ok(cfg:Find("backup_msg").text:find("Reset waiting"))
    H.click("toolbox_config", "backup_cancel")
    t.eq(B().Pending(), nil)
    t.eq(cfg:Find("backup_pending").visible, false)
  end)

  -- Owner, 2026-10-07: the game wrote a saved "/" as "\/" and then refused to load the file, dropping every
  -- setting of the character. The harness raises for a "/" in saved text; here text with "/" and "%" goes
  -- through sounds, muted effects, the Loot Tracker and the price cache, and comes back whole after a restart.
  t.test("text with / and % is saved without a slash and reads back the same", function()
    H.boot()
    Toolbox.Sounds.SetPath("buff_expiring", "my sounds/ding 100%.ogg")
    Toolbox.BuffBar.Mute("Ward/Shield")
    H.items({ { "Half/Half Ale", 2 }, { "100% Cotton", 1 } })
    H.advance(Toolbox.flushSeconds)                  -- the day is stored with the flush
    t.ok(H.S.memory["character:Tester"].sounds.paths.buff_expiring:find("%2F", 1, true), "stored encoded")
    H.restart(nil, true)
    t.eq(Toolbox.Sounds.GetPath("buff_expiring"), "my sounds/ding 100%.ogg")
    t.ok(Toolbox.BuffBar.IsMuted("Ward/Shield"))
    t.eq(Toolbox.Daily.day.items["Half/Half Ale"], 2)
    t.eq(Toolbox.Daily.day.items["100% Cotton"], 1)
  end)

  -- 2026-10-08: the game's loader refused a saved negative number ("Unexpected token : '-'") and dropped the file.
  t.test("negative, tiny and huge numbers are saved as text and read back as the numbers", function()
    H.boot()
    local T = Toolbox
    T.Save("location", { show = false, x = -40, y = 12.5, tiny = 0.00002, huge = 2e15, zero = -0.0,
                         nan = 0 / 0, list = { -1, 2, -3.25 }, text = "%N-5" })
    local raw = H.S.memory["character:Tester"].location
    t.eq(raw.x, "%N-40")
    t.eq(raw.y, 12.5, "an ordinary number stays a number")
    t.eq(type(raw.tiny), "string")
    t.eq(type(raw.huge), "string")
    t.eq(raw.zero, 0)
    t.eq(raw.nan, nil, "NaN isn't saved")
    t.eq(raw.text, "%25N-5", "text that looks like one stays text")
    H.restart(nil, true)
    local back = T.ReadSaved("location")
    t.eq(back.x, -40)
    t.eq(back.y, 12.5)
    t.eq(back.tiny, 0.00002)
    t.eq(back.huge, 2e15)
    t.eq(back.list[1], -1)
    t.eq(back.list[3], -3.25)
    t.eq(back.text, "%N-5")
  end)

  -- Saving only what the game's reader is known to take (owner, 2026-10-08, after the second lost file).
  t.test("any text is saved as plain ASCII and reads back the same; older text reads unchanged", function()
    H.boot()
    local T = Toolbox
    local text = 'say "hi"\\ back/slash\nnew line, 100% \195\132pfel %u00E4 %N5'
    T.Save("location", { note = text, [text] = true })
    local raw = H.S.memory["character:Tester"].location
    t.ok(not raw.note:find("[^ -~]"), "printable ASCII only: " .. raw.note)
    t.ok(not raw.note:find('["\\/]'), "no quote, backslash or slash: " .. raw.note)
    H.restart(nil, true)
    local back = T.ReadSaved("location")
    t.eq(back.note, text)
    t.eq(back[text], true, "keys too")
    H.S.memory["character:Tester"].legacy = { a = "100% sure", b = "Ward%2FShield", c = "plain" }
    local old = T.ReadSaved("legacy")
    t.eq(old.a, "100% sure")
    t.eq(old.b, "Ward/Shield")
    t.eq(old.c, "plain")
    t.eq(H.S.memory["character:Tester"].location[T.SAVE_FORMAT_KEY], 1, "saved marked")
    t.eq(back[T.SAVE_FORMAT_KEY], nil, "the mark isn't read back")
    -- review 23 (owner: upgrades from 1.3.0 on): as 1.3.0 saved text (as typed, unmarked), it reads as typed
    H.S.memory["character:Tester"].legacy = { a = "cost%20gold", b = "literal%u0041", c = "%N5", d = -4,
      ["key%20x"] = { "%41" } }
    old = T.ReadSaved("legacy")
    t.eq(old.a, "cost%20gold")
    t.eq(old.b, "literal%u0041")
    t.eq(old.c, "%N5", "text, not a number")
    t.eq(old.d, -4)
    t.eq(old["key%20x"][1], "%41", "keys and nested text too")
    T.Save("legacy", old)                        -- saved again: marked, and the same when read
    local again = T.ReadSaved("legacy")
    t.eq(again.a, "cost%20gold")
    t.eq(again.c, "%N5")
    t.eq(again["key%20x"][1], "%41")
    -- as 1.5.1 to 1.6.0 saved them (every "%" written "%25"), text that looks escaped reads as typed
    H.S.memory["character:Tester"].legacy = { a = "cost%2520gold", b = "literal%25u0041", c = "%25N5",
      ["key%2520x"] = "%252F" }
    old = T.ReadSaved("legacy")
    t.eq(old.a, "cost%20gold")
    t.eq(old.b, "literal%u0041")
    t.eq(old.c, "%N5", "text, not a number")
    t.eq(old["key%20x"], "%2F")
  end)

  -- Review 24: a list saved whole is marked too (wrapped), and reads back as the list.
  t.test("a list saved whole reads back the same; an unmarked one from before reads as it did", function()
    H.boot()
    local T = Toolbox
    local list = { -1, 0.00002, "Caf\195\169", "a/b", "%N5", "100%", { x = -2 } }
    T.Save("probe_list", list)
    local raw = H.S.memory["character:Tester"].probe_list
    t.eq(raw[T.SAVE_FORMAT_KEY], 1, "marked")
    H.restart(nil, true)
    local back = T.ReadSaved("probe_list")
    t.eq(#back, #list)
    for i = 1, 6 do t.eq(back[i], list[i], "item " .. i) end
    t.eq(back[7].x, -2)
    t.eq(back[T.SAVE_FORMAT_KEY], nil)
    t.eq(back[T.SAVE_LIST_KEY], nil)
    H.S.memory["character:Tester"].old_list = { "cost%20gold", "Ward%2FShield" }
    local old = T.ReadSaved("old_list")
    t.eq(old[1], "cost%20gold")
    t.eq(old[2], "Ward/Shield")
    H.S.memory["character:Tester"].probe_list = nil
    H.S.memory["character:Tester"].old_list = nil
  end)

  t.test("a value the game couldn't read back isn't saved: one key refused, said once, the rest saved", function()
    H.boot()
    local T = Toolbox
    t.eq(T.CheckSaved({ a = 1, b = "x", c = { true, 2.5 } }), true)
    for _, bad in ipairs({ { -1 }, { 0 / 0 }, { "a/b" }, { "\n" }, { [0] = 1 }, { [1.5] = 1 } }) do
      t.eq(T.CheckSaved(bad), false)
    end
    local loop = {}
    loop.self = loop
    t.eq(T.CheckSaved(loop), false)
    t.eq(T.CheckSaved({ string.rep("x", T.SAVE_MAX_CHARS + 1) }), false, "past the game's 256 KB")
    H.S.logs = {}
    t.eq(T.SetSavedVar("probe", { -1 }, "character"), false)
    t.eq(T.SetSavedVar("probe", { -2 }, "character"), false)
    t.eq(H.S.memory["character:Tester"].probe, nil, "never handed to the game")
    local said = 0
    for _, l in ipairs(H.S.logs) do if l:find("didn't save 'probe'") then said = said + 1 end end
    t.eq(said, 1, "said once")
    t.eq(T.SetSavedVar("other", { 1 }, "character"), true, "the rest still saves")
    T.saveRefused = {}
  end)

  t.test("recovery: a file with its number is left alone, even if older; no copy, nothing to do", function()
    H.boot()
    H.chat("/tbx location on")
    H.advance(2)
    ShroudFlushSavedVars()
    local older = H.S.disk["character:Tester"]
    older = Toolbox.Copy(older)
    H.chat("/tbx location facing off")
    H.advance(2)
    ShroudFlushSavedVars()
    H.S.disk["character:Tester"] = older       -- restored by hand from an older backup
    H.restart(nil)
    t.no(H.logged("couldn't read"))
    t.eq(Toolbox.Location.GetFacing(), true, "the older file's own setting kept")

    H.firstBoot()                                       -- a new player: nothing anywhere
    t.no(H.logged("couldn't read"))
  end)

  -- Each file's estimate against what the harness would write: every key counted, never below the real size.
  local function measuredWhole(label)
    for scope, keys in pairs(H.S.memory) do
      local mine = Toolbox.fileUse[scope == "account" and "account" or "character"]
      if scope == "account" or scope == "character:" .. H.S.char.name then
        for key in pairs(keys) do t.ok(mine.keys[key], label .. ": " .. scope .. " '" .. key .. "' measured") end
        t.ok(mine.total >= H.JsonSize(keys), label .. ": " .. scope .. " estimate " .. mine.total .. " below "
          .. H.JsonSize(keys))
      end
    end
  end

  t.test("each saved file is measured whole at start and kept measured by every write", function()
    H.boot()
    H.chat("/tbx buffs")
    H.chat("/tbx mark Bank")
    H.chat("/tbx settings export Raid")
    t.ok(H.logged("Exported your settings"), H.lastLog())
    H.advance(5)
    measuredWhole("after a session")
    reloadForReal()
    measuredWhole("after a reload")
  end)

  t.test("a write that would take a file past 256 KB is refused and named; the rest of the file still saves", function()
    H.boot()
    local big = { string.rep("a", 150000) }
    t.ok(Toolbox.SetSavedVar("test_big_a", big, "account"))
    local ok, _, kind = Toolbox.SetSavedVar("test_big_b", big, "account")
    t.eq(ok, false, "the second one doesn't fit")
    t.eq(kind, "full")
    t.ok(H.logged("Toolbox didn't save 'test_big_b': the account file is full"), H.lastLog())
    t.eq(H.S.memory.account.test_big_b, nil, "never handed to the game")
    t.ok(Toolbox.Flush() ~= false, "the file is still written (the harness raises past 256 KB)")
    t.ok(Toolbox.SetSavedVar("test_big_a", { "smaller" }, "account"), "a write that shrinks it is taken")
    t.ok(Toolbox.SetSavedVar("test_big_b", big, "account"), "and now the other fits")
    Toolbox.DeleteSaved("test_big_b", "account")
    Toolbox.DeleteSaved("test_big_a", "account")
    t.ok(Toolbox.FileUse("account") < 50000, "deletes are counted: " .. Toolbox.FileUse("account"))
    Toolbox.saveRefused.test_big_b = nil
  end)

  t.test("an older account file with 2,000 prices is cut to 600 at start; the other account writes then fit",
    function()
    local items = {}
    for i = 1, 2000 do
      items[string.format("an item with a long name %04d", i)] = { avg = i + 0.37, sold = i, last = "2026-09-20",
        day = string.format("2026-09-%02d", 1 + i % 28), at = 1234.5 }
    end
    H.boot({ account = { prices = { v = 1, items = items } } })
    local n = 0
    for _ in pairs(H.S.memory.account.prices.items) do n = n + 1 end
    t.eq(n, Toolbox.Prices.MAX_KEEP)
    H.advance(5)
    t.eq(next(Toolbox.saveRefused), nil, "nothing refused")
  end)

end
