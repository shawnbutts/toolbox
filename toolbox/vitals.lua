-- Toolbox: vitals.lua
-- Health & focus bars (/toolbox vitals): a movable HUD strip with a red health bar and a
-- blue focus bar, each with "current / max". A Size setting (75-250%) scales the whole strip.
--
-- Current values and maximums come from ShroudGetPlayerVitals (API 25), read once per tick. The
-- maximum is never shown below the current value (it is fractional: 950.36 with 951 current).
--
-- A third, gold Vigor bar (API 20, feature-detected: ShroudGetVigor / ShroudOnVigorChanged) shows
-- "64%" with the regen and crit bonuses in its tooltip. The reading is kept from the callback (core.lua)
-- and re-read every V.VIGOR_POLL s; the row hides while there is none (below the level where
-- Vigor applies) or when the "vigor" setting is off. Vigor never flashes.
--
-- Updated by a light periodic (V.TICK), touching the UI only when a shown value changes.

local T = Toolbox
local V = {}
Toolbox.Vitals = V

local UI = T.UI
local FRAME_ID = "toolbox_vitals"
local PERIODIC = "toolbox_vitals"

V.TICK = 0.2
V.WIDTH_MIN, V.WIDTH_MAX, V.WIDTH_DEFAULT = 20, 400, 220    -- bar length at 100% size
V.SCALE_MIN, V.SCALE_MAX, V.SCALE_DEFAULT = 75, 250, 100    -- percent
V.ROW_GAP = 2                                                 -- px between rows at 100%
V.BAR_THICKNESS = 0.5     -- bar height / line height (was 0.7: the bars touched, "looks like a flag")
V.BASE_FONT = 12                                             -- text size at 100%

-- Backgrounds for the numbers. Dark is black at the `shade` setting (owner, 2026-10-15: every strip's background
-- strength set alike; the theme class `inset` before 1.9.0, which can't be made lighter). Light was the class
-- `card`, which showed nothing behind a label in game, so it is a panel in the theme colour @text (the skin's light
-- text colour) with dark text on it (the theme has no dark text colour). Both panels sit on a wrapper around the
-- number: a colour set on the label itself can't be unset later.
V.BACKGROUNDS = {
  { name = "None" },
  { name = "Dark", shade = true },
  { name = "Light", color = "@text", darkText = true },
}
V.DARK_TEXT = "#1a1a1a"

-- Flashing when low: below `flashBelow` % the bar and its number swap colours every
-- FLASH_TICKS ticks (0.4 s), to the theme's bright text colour.
V.FLASH_COLOR = "@text-bright"
V.FLASH_TICKS = 2
V.FLASH_MIN, V.FLASH_MAX, V.FLASH_DEFAULT = 1, 95, 20
V.HOME = { 40, 300 }
V.NUDGE = 10
-- `current` / `max`: the fields of ShroudGetPlayerVitals()'s table.
V.BARS = {
  { key = "health", current = "health", max = "maxHealth", color = "@red", label = "Health" },
  { key = "focus", current = "focus", max = "maxFocus", color = "@blue", label = "Focus" },
  { key = "vigor", vigor = true, color = "@gold", label = "Vigor" },
}
V.VIGOR_POLL = 5          -- seconds between re-reads of ShroudGetVigor (the callback is the main source)

local prefs = { show = false }
local content = nil       -- the bar rows (in a strip owned by Toolbox.Hud)
local el = {}
local shown = {}          -- key -> { value = bar fill, text = label text } last set
local barEls = {}         -- key -> { bar = Bar, text = Label } (set at build)
local vigor = nil         -- the last Vigor reading (V.ReadVigor's shape), nil when there is none
local vigorShow = { 0, "--", "Vigor" }   -- its fill, text and tooltip, formatted once per reading
local lastVigorRead = -math.huge
local vigorRowShown = nil

-- ---------------------------------------------------------------------------
-- Model
-- ---------------------------------------------------------------------------

local function readable(n) return type(n) == "number" and n == n and n ~= InvalidStatResult end

-- Bar fill (0..1) and text for a current value and a maximum (either may be missing).
-- The maximum is never below the current value (the stat is fractional: 942.23 at 943).
function V.Format(current, max)
  if not readable(current) or current < 0 then return 0, "--" end
  local cur = math.floor(current + 0.5)
  if not readable(max) or max <= 0 then return 1, tostring(cur) end
  local m = math.max(math.floor(max + 0.5), cur)
  return m > 0 and cur / m or 0, cur .. " / " .. m
end

-- ShroudGetPlayerVitals()'s answer (a fresh table per call), read at most once per game time; nil when
-- there is no character. Read through T.Field like every game result: API 25 gives a plain table, but the
-- buff lists were game objects before it (review, 2026-09-30).
local vitalsAt, vitalsNow = nil, nil
function V.Vitals()
  local now = T.Now()
  if vitalsAt ~= now then
    local ok, v = pcall(ShroudGetPlayerVitals)
    vitalsAt, vitalsNow = now, (ok and (type(v) == "table" or type(v) == "userdata")) and v or nil
  end
  return vitalsNow
end

-- Current and max for one bar definition (nil when unreadable).
function V.Read(bar)
  local v = V.Vitals()
  if not v then return nil, nil end
  local current, max = T.Field(v, bar.current), T.Field(v, bar.max)
  return readable(current) and current or nil, readable(max) and max or nil
end

-- Vigor (API 20): ShroudGetVigor()'s answer (a table or a game object) as plain data
-- { vigor, max, percent, rested, health, focus, crit }, or nil when there is none.
function V.ReadVigor(v)
  if v == nil then return nil end
  local function num(k)
    local x = T.Field(v, k)
    return (type(x) == "number" and x == x) and x or nil
  end
  local out = { vigor = num("vigor"), max = num("max") or 100, percent = num("percent"),
                rested = T.Field(v, "rested") == true, health = num("healthRegenBonus") or 0,
                focus = num("focusRegenBonus") or 0, crit = num("critBonus") or 0 }
  if not out.vigor then return nil end
  if not out.percent then out.percent = math.floor(out.vigor * 100 / math.max(1, out.max)) end
  return out
end

-- Bar fill (0..1), text and tooltip for a Vigor reading.
function V.FormatVigor(v)
  if not v then return 0, "--", "Vigor" end
  local fill = math.max(0, math.min(1, v.vigor / math.max(1, v.max)))
  local tip = string.format("Vigor %d%%%s\n+%s%% health regen, +%s%% focus regen, +%s%% critical chance",
    math.floor(v.percent), v.rested and " (rested)" or "", tostring(v.health), tostring(v.focus), tostring(v.crit))
  return fill, math.floor(v.percent) .. "%", tip
end

function V.HasVigor() return type(ShroudGetVigor) == "function" end

-- From ShroudOnVigorChanged (core.lua), and the periodic re-read.
function V.OnVigorChanged(v)
  vigor = V.ReadVigor(v)
  lastVigorRead = T.Now()
  vigorShow[1], vigorShow[2], vigorShow[3] = V.FormatVigor(vigor)
end

local function readVigorNow()
  if not V.HasVigor() then
    if vigor then V.OnVigorChanged(nil) end
    lastVigorRead = T.Now()
    return
  end
  local ok, v = pcall(ShroudGetVigor)
  V.OnVigorChanged(ok and v or nil)
end

-- ---------------------------------------------------------------------------
-- HUD frame
-- ---------------------------------------------------------------------------

local function width() return prefs.width or V.WIDTH_DEFAULT end
local function scale() return prefs.scale or V.SCALE_DEFAULT end
local function showText() return prefs.showText ~= false end
local function showBars() return prefs.showBars ~= false end
local function vigorShown() return prefs.vigor ~= false and vigor ~= nil end

-- How many bar rows show (the Vigor row only while there is a reading).
local function rowCount()
  local n = 0
  for _, bar in ipairs(V.BARS) do
    if not bar.vigor or vigorShown() then n = n + 1 end
  end
  return n
end

-- A V.BACKGROUNDS entry by name (None for anything else).
function V.BackgroundNamed(name)
  for _, bg in ipairs(V.BACKGROUNDS) do
    if bg.name == name then return bg end
  end
  return V.BACKGROUNDS[1]
end

local function background() return V.BackgroundNamed(prefs.bg) end

-- The theme class for the current background, or nil.
function V.BackgroundClass()
  return background().class
end

-- The panel colour for the current background (on the wrapper), or nil.
function V.BackgroundPanel()
  return background().color
end

-- Everything's size from one factor (Shroud.UI has no zoom): text, line height, bar
-- thickness and length, the gap and number box, and the strip itself. The number box has a
-- fixed width so both bars line up; its text is left-aligned so it sits right after the bar.
-- The sizes for bars / numbers shown or not on background `bg` (a V.BACKGROUNDS entry); the target HUD
-- has its own (V.MetricsFor).
local function metrics(bars, text, bg)
  local f = scale() / 100
  local font = math.max(9, math.min(32, math.floor(V.BASE_FONT * f + 0.5)))   -- fontSize is 9..32
  local line = math.ceil(font * 1.15) + 1
  local m = {
    font = font, line = line,
    barH = math.max(3, math.floor(line * V.BAR_THICKNESS + 0.5)),
    barW = math.floor(width() * f + 0.5),
    gap = math.max(2, math.floor(4 * f + 0.5)),
    textW = math.ceil(font * 5.2),        -- room for "9999 / 9999"
    rowGap = math.max(2, math.floor(V.ROW_GAP * f + 0.5)),   -- rows are a text line high
  }
  local hasBg = bg.class or bg.color or bg.shade
  m.pad = hasBg and math.max(2, math.floor(3 * f + 0.5)) or 0   -- room around the text on a background
  m.edge = T.Window.LookEdge()          -- a bar look's slot, each side (0 flat): the bar keeps its own size inside
  if not bars then m.barW, m.gap, m.edge = 0, 0, 0 end
  if not text then m.textW, m.gap, m.pad = 0, 0, 0 end
  m.contentW = m.barW + 2 * m.edge + m.gap + m.textW + 2 * m.pad
  return m
end

function V.Metrics()
  local m = metrics(showBars(), showText(), background())
  m.contentH = rowCount() * (m.line + m.rowGap)
  m.frameW = T.Hud.Grip() + m.contentW + 8        -- when in its own strip
  m.frameH = m.contentH + 8
  return m
end

-- The same sizes for another set of options (the target HUD's): bars and numbers shown or not, and the
-- background's name.
function V.MetricsFor(bars, text, bgName) return metrics(bars, text, V.BackgroundNamed(bgName)) end

local looks = {}             -- each bar's T.Window.LookBar handle, by key
-- Colours for a bar and its number, normal or in the "flash" half of a low-value flash.
-- Numbers: dark on the Light panel; the bar's colour when the bars are hidden (so health and
-- focus can still be told apart); otherwise the theme's text colour.
-- ColorsFor: the same for a bar colour, a background entry and whether the bars show (pure).
function V.ColorsFor(color, flashing, bg, barsShown)
  local text = nil
  if bg.darkText then
    text = flashing and color or V.DARK_TEXT
  elseif not barsShown then
    text = flashing and V.FLASH_COLOR or color
  else
    text = flashing and color or "@text"
  end
  return flashing and V.FLASH_COLOR or color, text
end

function V.Colors(bar, flashing)
  return V.ColorsFor(bar.color, flashing, background(), showBars())
end

-- A number label's style for metrics m in colour `color` (shared with the target HUD).
function V.NumberStyle(m, color)
  return { fontSize = m.font, height = m.line, minHeight = m.line, maxHeight = m.line, marginTop = 0,
           marginBottom = 0, paddingTop = 0, paddingBottom = 0,
           width = m.textW + 2 * m.pad, paddingLeft = m.pad, paddingRight = m.pad, textAlign = "left",
           whiteSpace = "nowrap", color = color }
end

local function textStyle(m, bar)
  local _, color = V.Colors(bar, false)
  return V.NumberStyle(m, color)
end

-- The wrapper around a number: the gap after the bar, and the panel (background entry `bg`; Dark at `shade` %).
function V.WrapStyle(m, bg, shade)
  local panel = bg.color
  if bg.shade then panel = T.ShadeColor(T.ShadeOf(shade)) end
  return { marginLeft = m.gap, backgroundColor = panel or "#00000000", borderRadius = panel and 3 or 0 }
end
local function wrapStyle(m) return V.WrapStyle(m, background(), prefs.shade) end

-- A number label's classes on background `bg`.
function V.NumberClass(bg)
  if bg.class then return { "text", bg.class } end
  return "text"
end

-- Builds the bar rows and returns them; Toolbox.Hud puts them in a strip.
function V.BuildContent()
  local m = V.Metrics()
  local rows = {}
  for _, bar in ipairs(V.BARS) do
    looks[bar.key] = T.Window.LookBar({ id = bar.key .. "_bar", color = bar.color, tooltip = bar.label,
      w = m.barW, h = m.barH, visible = showBars() })
    rows[#rows + 1] = UI.Row{ id = bar.key .. "_row", visible = not bar.vigor or vigorShown(),
      style = { alignItems = "center", marginBottom = m.rowGap }, children = {
      looks[bar.key].el,
      UI.Row{ id = bar.key .. "_wrap", style = wrapStyle(m), visible = showText(), children = {
        UI.Label{ id = bar.key .. "_text", text = "", class = V.NumberClass(background()), style = textStyle(m, bar),
          tooltip = bar.label },
      } },
    } }
  end
  content = UI.Column{ id = "vitals", children = rows }
  el, shown = {}, {}
  for _, bar in ipairs(V.BARS) do
    el[bar.key .. "_bar"] = looks[bar.key].bar
    el[bar.key .. "_text"] = content:Find(bar.key .. "_text")
    el[bar.key .. "_wrap"] = content:Find(bar.key .. "_wrap")
    el[bar.key .. "_row"] = content:Find(bar.key .. "_row")
    barEls[bar.key] = { bar = el[bar.key .. "_bar"], text = el[bar.key .. "_text"] }
  end
  vigorRowShown = vigorShown()
  return content
end

-- For Toolbox.Hud: the strip was destroyed; V.Tick skips the bars until BuildContent runs again.
function V.Unbuilt()
  content, vigorRowShown = nil, nil
  looks = {}
end

-- The health and focus rows' heights as laid out (GetSize; nil before the first layout or unbuilt).
-- The mirrored target copies them, so its bars sit level with these (owner, 2026-09-29: "lower than mine").
function V.RowHeights()
  if not content then return nil, nil end
  local function h(e)
    if not e then return nil end
    local ok, _, height = pcall(e.GetSize, e)
    if ok and type(height) == "number" and height > 0 then return height end
    return nil
  end
  return h(el.health_row), h(el.focus_row)
end

function V.ContentSize()
  local m = V.Metrics()
  return m.contentW, m.contentH
end
function V.GetSavedPosition() return prefs.x, prefs.y end
function V.SavePosition(x, y)
  if x ~= prefs.x or y ~= prefs.y then
    prefs.x, prefs.y = x, y
    T.Save("vitals", prefs)
  end
end

V.FRAME_ID = FRAME_ID
local mover = T.Hud.MoverFor("vitals", V.HOME)
V.GetPosition, V.MoveTo, V.Nudge, V.ResetPosition = mover.Get, mover.MoveTo, mover.Nudge, mover.Reset

local ticks = 0
local previewUntil = -math.huge
V.PREVIEW_SECONDS = 5

-- Flashes both bars for V.PREVIEW_SECONDS whatever the values, to see what it looks like.
-- Returns false (and says why) when the strip is hidden.
function V.PreviewFlash()
  if not prefs.show then
    T.Print("Show the health & focus bars first (/" .. T.commands[1] .. " vitals), then test the flash.")
    return false
  end
  previewUntil = T.Now() + V.PREVIEW_SECONDS
  T.Print("Flashing the bars for " .. V.PREVIEW_SECONDS .. " s...")
  return true
end

-- True while a value is below the flash threshold (and flashing is on).
function V.IsLow(current, value)
  return prefs.flash ~= false and type(current) == "number" and value < (prefs.flashBelow or V.FLASH_DEFAULT) / 100
end

-- Five times a second, so it allocates nothing on a quiet tick: one state table per bar (updated in
-- place; `shown = {}` elsewhere forces a full re-apply) and the bars' elements looked up once at build.
-- Replace the game's health bars (API 28, owner, 2026-10-04): the player's frame drops its health, focus and
-- Vigor bars while ours are on screen (not while a combat-only Toolbelt is hidden), so the screen doesn't have two
-- sets. The game takes the hide back when Toolbox reloads or stops, and nothing is saved: applied again from every
-- tick while wanted, as the buff bar's is.
local stockHidden = false
function V.CanReplace() return type(ShroudSetPlayerVitalBarsVisible) == "function" end
function V.GetReplace() return prefs.replaceStock == true end

local function applyStock()
  if not V.CanReplace() then return end
  local want = prefs.replaceStock == true and prefs.show == true and content ~= nil and T.Hud.PartOnScreen("vitals")
  if want then
    local visible = type(ShroudIsPlayerVitalBarsVisible) == "function" and ShroudIsPlayerVitalBarsVisible()
    if not stockHidden or visible == true then
      pcall(ShroudSetPlayerVitalBarsVisible, false)
      stockHidden = true
    end
  elseif stockHidden then
    pcall(ShroudSetPlayerVitalBarsVisible, true)
    stockHidden = false
  end
end

function V.SetReplace(on)
  if not V.CanReplace() then return false end
  prefs.replaceStock = on == true
  T.Save("vitals", prefs)
  applyStock()
  T.Config.Sync()
  return true
end

function V.Tick()
  applyStock()
  ticks = ticks + 1
  local phase = math.floor(ticks / V.FLASH_TICKS) % 2 == 1
  local now = T.Now()
  if now - lastVigorRead >= V.VIGOR_POLL then readVigorNow() end
  if content and vigorShown() ~= vigorRowShown then       -- Vigor appeared, went away, or was switched
    vigorRowShown = vigorShown()
    el.vigor_row:SetVisible(vigorRowShown)
    T.Hud.Refresh()
  end
  if content and prefs.show then
    for _, bar in ipairs(V.BARS) do
      local current, max, value, text, tip = nil, nil, nil, nil, nil
      local last = shown[bar.key]
      if not last then
        last = {}
        shown[bar.key] = last
      end
      if bar.vigor then
        value, text, tip = vigorShow[1], vigorShow[2], vigorShow[3]
      else
        current, max = V.Read(bar)
        if current ~= nil and current == last.current and max == last.max then   -- unchanged: no new text
          value, text = last.value, last.text
        else
          value, text = V.Format(current, max)
        end
      end
      local flashing = not bar.vigor and (V.IsLow(current, value) or now < previewUntil) and phase
      local els = barEls[bar.key]
      if value ~= last.value then els.bar:SetValue(value) end
      if text ~= last.text then els.text:SetText(text) end
      if tip then
        T.SetTooltip(els.bar, tip)
        T.SetTooltip(els.text, tip)
      end
      if flashing ~= last.flashing then
        local barColor, textColor = V.Colors(bar, flashing)
        els.bar:SetColor(barColor)
        els.text:SetStyle{ color = textColor }
      end
      last.value, last.text, last.flashing, last.current, last.max = value, text, flashing, current, max
    end
  end
end

function V.Init()
  local saved = T.ReadSaved("vitals")
  prefs = { show = false }
  if type(saved) == "table" then
    prefs.show = saved.show == true
    if type(saved.width) == "number" and saved.width >= V.WIDTH_MIN and saved.width <= V.WIDTH_MAX then
      prefs.width = math.floor(saved.width)
    end
    if type(saved.scale) == "number" and saved.scale >= V.SCALE_MIN and saved.scale <= V.SCALE_MAX then
      prefs.scale = math.floor(saved.scale)
    end
    prefs.showText = saved.showText ~= false
    prefs.showBars = saved.showBars ~= false
    if not prefs.showText and not prefs.showBars then prefs.showText = true end
    if type(saved.bg) == "string" then prefs.bg = saved.bg end
    if type(saved.shade) == "number" then prefs.shade = T.ShadeOf(saved.shade) end
    prefs.flash = saved.flash ~= false
    if type(saved.flashBelow) == "number" and saved.flashBelow >= V.FLASH_MIN and saved.flashBelow <= V.FLASH_MAX then
      prefs.flashBelow = math.floor(saved.flashBelow)
    end
    if type(saved.x) == "number" and type(saved.y) == "number" then prefs.x, prefs.y = saved.x, saved.y end
    prefs.vigor = saved.vigor ~= false
    prefs.replaceStock = saved.replaceStock == true
  end
  stockHidden = false
  vigor, lastVigorRead, vigorRowShown = nil, -math.huge, nil
  vigorShow[1], vigorShow[2], vigorShow[3] = V.FormatVigor(nil)
  readVigorNow()                     -- the callback fires only on a change: read the start here
  T.Hud.Register("vitals", V)
  T.RegisterPeriodic(PERIODIC, V.Tick, V.TICK, true)
end

-- ---------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------

-- /toolbox vitals debug: what each source holds and what the bar shows.
function V.DebugLines()
  local lines = {}
  for _, bar in ipairs(V.BARS) do
    if bar.vigor then
      local raw = nil
      if V.HasVigor() then
        local ok, v = pcall(ShroudGetVigor)
        raw = ok and v or nil
      end
      local fill, text = V.FormatVigor(vigor)
      lines[#lines + 1] = string.format("Vigor: ShroudGetVigor %s; vigor %s, percent %s, max %s, rested %s; "
        .. "bonuses health %s, focus %s, crit %s; showing \"%s\", fill %.2f, setting %s",
        V.HasVigor() and type(raw) or "missing (needs API 20)", tostring(T.Field(raw, "vigor")),
        tostring(T.Field(raw, "percent")), tostring(T.Field(raw, "max")), tostring(T.Field(raw, "rested")),
        tostring(T.Field(raw, "healthRegenBonus")), tostring(T.Field(raw, "focusRegenBonus")),
        tostring(T.Field(raw, "critBonus")), text, fill, prefs.vigor ~= false and "on" or "off")
    else
    local v = V.Vitals()
    local current, max = V.Read(bar)
    local fill, text = V.Format(current, max)
    local function show(x) return type(x) == "number" and string.format("%g", x) or (type(x) .. " " .. tostring(x)) end
    lines[#lines + 1] = string.format("%s: ShroudGetPlayerVitals %s = %s, %s = %s -> \"%s\", fill %.2f",
      bar.label, bar.current, show(T.Field(v, bar.current)), bar.max, show(T.Field(v, bar.max)), text, fill)
    end
  end
  -- What the rows asked for next to what the game laid out (does a Bar honour its height?).
  local m = V.Metrics()
  local function size(e)
    if not e then return "?" end
    local ok, w, h = pcall(e.GetSize, e)
    if not ok then return "?" end
    return tostring(w) .. "x" .. tostring(h)
  end
  lines[#lines + 1] = string.format("Layout: asked bar %dx%d, row %d high, %d px between rows; laid out: "
    .. "health bar %s, health row %s, focus row %s", m.barW, m.barH, m.line, m.rowGap,
    size(content and el.health_bar), size(content and el.health_row), size(content and el.focus_row))
  return lines
end

function V.IsShown() return prefs.show == true end

function V.SetShown(on)
  prefs.show = on == true
  T.Save("vitals", prefs)
  shown = {}
  T.Hud.Refresh()
  V.Tick()
  T.Config.Sync()
end

function V.Toggle() V.SetShown(not prefs.show) end

-- Re-applies the sizes to every element and the strip (after a width or size change).
local function applySize()
  if T.Target then T.Target.ApplySize() end   -- the Toolbelt's target bars match these
  if not content then return end
  local m = V.Metrics()
  for _, bar in ipairs(V.BARS) do
    T.Window.SizeLookBar(looks[bar.key], m.barW, m.barH)
    looks[bar.key].el:SetVisible(showBars())
    el[bar.key .. "_text"]:SetStyle(textStyle(m, bar))
    el[bar.key .. "_wrap"]:SetStyle(wrapStyle(m))
    el[bar.key .. "_wrap"]:SetVisible(showText())
    V.SwapBackgroundClass(el[bar.key .. "_text"], background())
  end
  T.Hud.Refresh()
  shown = {}                                -- colours were reset: re-apply on the next tick
end

-- Gives a number label the theme class of background `bg` (and none of the others').
function V.SwapBackgroundClass(label, bg)
  for _, b in ipairs(V.BACKGROUNDS) do
    if b.class then label:RemoveClass(b.class) end
  end
  if bg.class then label:AddClass(bg.class) end
end

local function inRange(n, lo, hi) return type(n) == "number" and n == math.floor(n) and n >= lo and n <= hi end

function V.SetWidth(n)
  if not inRange(n, V.WIDTH_MIN, V.WIDTH_MAX) then return false end
  prefs.width = n
  T.Save("vitals", prefs)
  applySize()
  T.Config.Sync()
  return true
end

function V.GetWidth() return width() end

-- Size of the whole strip, in percent (V.SCALE_MIN..V.SCALE_MAX).
function V.SetScale(n)
  if not inRange(n, V.SCALE_MIN, V.SCALE_MAX) then return false end
  prefs.scale = n
  T.Save("vitals", prefs)
  applySize()
  T.Config.Sync()
  return true
end

function V.GetScale() return scale() end

-- Shows or hides the numbers / the bars. Refuses to hide the last one (hide the strip with
-- /toolbox vitals instead). Returns true when the setting took.
local function setPart(key, on)
  local other = nil                        -- the other part (not `a and b or c`: b can be false)
  if key == "showText" then other = showBars() else other = showText() end
  if not on and not other then
    T.Print("The bars and the numbers can't both be off; hide the strip with /" .. T.commands[1] .. " vitals.")
    T.Config.Sync()
    return false
  end
  prefs[key] = on == true
  T.Save("vitals", prefs)
  shown = {}
  applySize()
  V.Tick()
  T.Config.Sync()
  return true
end

function V.SetShowText(on) return setPart("showText", on) end
function V.SetShowBars(on) return setPart("showBars", on) end
function V.GetShowText() return showText() end
function V.GetShowBars() return showBars() end

-- Background behind the numbers by display name (any case): None, Dark or Light.
function V.SetBackground(name)
  local found = nil
  for _, bg in ipairs(V.BACKGROUNDS) do
    if bg.name:lower() == tostring(name or ""):lower() then found = bg end
  end
  if not found then return false end
  prefs.bg = found.name
  T.Save("vitals", prefs)
  applySize()
  T.Config.Sync()
  return true
end

function V.GetBackground() return background().name end

-- The Dark panel's strength (0..T.SHADE_MAX %), set in place.
function V.GetShade() return T.ShadeOf(prefs.shade) end
function V.SetShade(n)
  if type(n) ~= "number" or T.ShadeOf(n) ~= n then return false end
  prefs.shade = n
  T.Save("vitals", prefs)
  applySize()
  T.Config.Sync()
  return true
end

-- Flash when low: on/off, and the threshold in percent.
function V.SetFlash(on)
  prefs.flash = on == true
  T.Save("vitals", prefs)
  shown = {}
  T.Config.Sync()
end

function V.GetFlash() return prefs.flash ~= false end

function V.SetFlashBelow(n)
  if not inRange(n, V.FLASH_MIN, V.FLASH_MAX) then return false end
  prefs.flashBelow = n
  T.Save("vitals", prefs)
  T.Config.Sync()
  return true
end

-- The Vigor row (shown while there is a reading).
function V.GetShowVigor() return prefs.vigor ~= false end

function V.SetShowVigor(on)
  prefs.vigor = on == true
  T.Save("vitals", prefs)
  shown = {}
  V.Tick()
  T.Config.Sync()
end

function V.GetFlashBelow() return prefs.flashBelow or V.FLASH_DEFAULT end

function V.BackgroundNames()
  local out = {}
  for _, bg in ipairs(V.BACKGROUNDS) do out[#out + 1] = bg.name end
  return out
end

-- The strip has its own Size setting, so the global text size and spacing don't change it.
-- (Kept so Toolbox.Window.ApplyText can call every text user alike.)
function V.ApplyText() end

-- ===========================================================================
-- Toolbox.Target: the target HUD (/toolbox target)
-- ===========================================================================
-- One row: the target's health and focus as bars the size of the player's (the name and numbers are in the
-- tooltip; owner, 2026-09-29; the name can also go above the bars, `name`, owner 2026-10-19 from a player's request:
-- which mob you have targeted), then its effects as icons with
-- the buff bar's clock sweep: debuffs (outlined) first, then the soonest to end. Its own strip, or the
-- Toolbelt's last row (built by the buff bar, like the consumables and equipment rows: TG.BuildRow,
-- TG.Glued, TG.GluedCount). Every value is what the game's own target frame shows: a creature hiding its
-- health reads full ("health hidden"). The API doesn't say who applied an effect, so every effect on the
-- target is listed, not only yours.
--
-- Read every TG.POLL seconds while built and at once on ShroudOnTargetChanged (core.lua). The grouped
-- list (ShroudGetTargetBuff: debuff flags and full durations) is read only when the target or its effect
-- count changes, or every TG.GROUP_EVERY seconds; the flat getters give names, time left, icons, tooltips.
-- Saved var "target": { show = bool (default false), glue = bool (default true), place = "top"|"bottom"
-- (in the Toolbelt: above the buffs, the default, or under everything), x, y }.
-- Its look has the health bars' options, its own (owner, 2026-10-01): bars, numbers ("current / max",
-- off by default), the number background and flashing when low. Size and Bar length stay the health bars',
-- so the two line up. Every element is built in every form, hidden when off: a change restyles in place.
-- On top its row keeps its height while there's no target, so the buffs under it don't jump each time
-- you pick up or drop a target (the strip is anchored at its top-left grip).

local TG = {}
Toolbox.Target = TG

TG.FRAME_ID = "toolbox_target"
TG.HOME = { 40, 420 }
TG.SLOTS = 8                 -- effect icons at most
TG.POLL = 0.25
TG.GROUP_EVERY = 2
TG.PLACES = { top = "Above the buffs", bottom = "Under everything", left = "Left of your bars (mirrored)" }
TG.PLACE_ORDER = { "top", "bottom" }  -- the Target row choices; "left" comes from the Mirrored checkbox
TG.LEFT_SLOTS = 5            -- icons when mirrored on the left (its width is always kept: keep it small)
-- Options (owner, 2026-09-29): which effects show ("all", "debuffs" only, or "none": just the bars) and
-- how many icons at most (1..TG.SLOTS; unset = TG.SLOTS, or TG.LEFT_SLOTS mirrored).
-- "mine" (API 47, request 31; the QA preview, 2026-10-27): only the effects you put on it (the rune's FromYou).
TG.EFFECTS = { "all", "debuffs", "mine", "none" }
TG.EFFECT_LABELS = { all = "All", debuffs = "Debuffs only", mine = "Only mine (what you cast)",
                     none = "None (just the bars)" }
function TG.HasMine() return type(ShroudLuaApiVersion) == "number" and ShroudLuaApiVersion >= 47 end
-- The choices this game client offers (Only mine needs API 47's FromYou).
function TG.EffectChoices()
  local out = {}
  for _, key in ipairs(TG.EFFECTS) do
    if key ~= "mine" or TG.HasMine() then out[#out + 1] = key end
  end
  return out
end
TG.HINT = "Target"           -- shown in its kept space while settings are open and there's no target
local TPERIODIC = "toolbox_target"

TG.FLASH_HALF = 0.5          -- seconds each half of a low-value flash (two polls)

local function defaultPrefs()
  return { show = false, glue = true, place = "top", mirror = false, effects = "all", bars = true, numbers = false,
           name = false, bg = "None", flash = false, flashBelow = V.FLASH_DEFAULT, hidePet = true }
end
local tprefs = defaultPrefs()
local tContent, tInfo, tHealth, tFocus = nil, nil, nil, nil
local tLooks = {}            -- the two bars' T.Window.LookBar handles (health, focus): show / hide and size them
local tText = {}             -- [1] health, [2] focus: { wrap = Row, label = Label }
local tName = nil            -- the name line above the bars (TG.NameShown)
local tBody = nil            -- mirrored: the row under the name line (the icons and the bars)
local tFlashing = {}         -- [1] / [2]: whether that bar is in its flash colours now
local tSlots = {}
local tShownCount = nil      -- cells the row takes (for the strip's size), when it last changed
local tHas = nil             -- whether the last poll had a target
local tId, tCount, tGroupAt = nil, nil, -math.huge
local diffFor, diff = nil, nil    -- the target whose difficulty was read (TG.Difficulty), and it
local tInfoBy = {}           -- rune name -> { debuff = bool, total = seconds }, from the grouped list
local tRaw = {}              -- reused: one entry per effect this poll
local tList = {}             -- reused: what the slots show, sorted

local function tSave() T.Save("target", tprefs) end
local function iconSize() return T.BuffBar.GetSize() end

-- The number beside a bar (pure): "750 / 1000", shortened past 9,999 ("12.5k / 15k"; the tooltip has the
-- whole), "hidden" or "dead".
local function short(n)
  if n < 10000 then return tostring(n) end
  if n < 100000 then
    local k = string.format("%.1f", n / 1000):gsub("%.0$", "")
    return k .. "k"
  end
  if n < 10000000 then return math.floor(n / 1000 + 0.5) .. "k" end
  return math.floor(n / 1000000 + 0.5) .. "m"
end
function TG.NumberText(cur, max, hidden, dead)
  if dead then return "dead" end
  if hidden then return "hidden" end
  if type(cur) ~= "number" or cur < 0 then return "--" end
  local c = math.floor(cur + 0.5)
  if type(max) ~= "number" or max <= 0 then return short(c) end
  return short(c) .. " / " .. short(math.max(math.floor(max + 0.5), c))
end

-- A name as compared for the pet check (pure): its first line, without an "<owner>" tag, trimmed and in
-- lower case. In game (2026-10-02) both ShroudGetPetInfo's Name and the target's name were "kitty\n<shawn>".
function TG.BaseName(s)
  if type(s) ~= "string" then return "" end
  local nl = s:find("\n", 1, true)
  if nl then s = s:sub(1, nl - 1) end
  local lt = s:find("<", 1, true)
  if lt and lt > 1 then s = s:sub(1, lt - 1) end
  return T.Trim(s):lower()
end

-- Whether the target is your own pet (pure). The API has no pet id, so: the pet's name from
-- ShroudGetPetInfo (`pet`, its table; compared by TG.BaseName), and its maximum health too whenever both
-- report one (a wild "Wolf" beside your tamed "Wolf" all but never has the same). A target name carrying an
-- owner ("kitty\n<shawn>", confirmed 2026-10-02) must match the pet's whole name, owner included, so another
-- player's "kitty" isn't taken for yours.
function TG.IsPet(name, max, pet)
  if pet == nil or type(name) ~= "string" or name == "" then return false end
  local full = T.Field(pet, "Name")
  local petName = TG.BaseName(full)
  if petName == "" or petName ~= TG.BaseName(name) then return false end
  if name:find("<", 1, true) and type(full) == "string" and full:find("<", 1, true)
      and T.Trim(name):lower() ~= T.Trim(full):lower() then
    return false                                   -- the same name, someone else's pet
  end
  local petMax = T.Field(pet, "MaxHealth")
  if type(petMax) == "number" and petMax > 0 and type(max) == "number" and max > 0 then
    return math.abs(petMax - max) < 1
  end
  return true
end

-- "73%", "health hidden" or "dead" for the name line (pure).
function TG.HealthText(cur, max, hidden, dead)
  if dead then return "dead" end
  if hidden then return "health hidden" end
  if type(cur) ~= "number" or type(max) ~= "number" or max <= 0 then return "" end
  return math.floor(math.max(0, math.min(1, cur / max)) * 100 + 0.5) .. "%"
end

-- The name to show (pure): the game's (from API 25 the one its target frame shows, "" for a target with
-- no name at all), or "Unnamed".
function TG.Name(name)
  if type(name) ~= "string" or name == "" or name == "None" then return "Unnamed" end
  return name
end

-- The name line's text (pure): on one line (another player's pet, "kitty\n<shawn>", reads "kitty <shawn>").
function TG.FitName(name)
  return (TG.Name(name):gsub("%s*\n%s*", " "))
end

-- Sorts effects for the row (pure): debuffs first, then the soonest to end (permanent ones, 0 left,
-- last), then by name.
function TG.Before(a, b)
  if a.debuff ~= b.debuff then return a.debuff end
  local ra = (a.remaining > 0) and a.remaining or math.huge
  local rb = (b.remaining > 0) and b.remaining or math.huge
  if ra ~= rb then return ra < rb end
  return a.name < b.name
end

-- Groups the flat effects (`raw`, entries { name, remaining, index }) by name, keeping every index (`indices`,
-- for the tooltip) and the longest time left, fills in debuff and full duration from `infoBy`, sorts them
-- (TG.Before) and writes at most `max` into `out` (reused entries). Returns how many. Pure.
function TG.Collect(raw, n, infoBy, out, max, debuffsOnly, mineOnly)
  local count = 0
  for i = 1, n do
    local r = raw[i]
    local found = nil
    local info = infoBy[r.name]
    local skip = (debuffsOnly == true and not (info ~= nil and info.debuff == true))
      or (mineOnly == true and not (info ~= nil and info.mine == true))
    for j = 1, count do
      if out[j].name == r.name then found = out[j] end
    end
    if skip then                                     -- a buff with debuffs only, another's with only mine: out
      found = nil
    elseif found then
      found.indices[#found.indices + 1] = r.index      -- every effect's index, for its tooltip
      if r.remaining > found.remaining then found.remaining, found.index = r.remaining, r.index end
    else
      count = count + 1
      local e = out[count] or {}
      out[count] = e
      local indices = e.indices or {}
      for k = #indices, 1, -1 do indices[k] = nil end
      indices[1] = r.index
      e.name, e.remaining, e.index, e.indices = r.name, r.remaining, r.index, indices
      e.debuff = info ~= nil and info.debuff == true
      e.total = info ~= nil and info.total or 0
    end
  end
  for j = count + 1, #out do out[j] = nil end
  table.sort(out, TG.Before)
  for j = max + 1, #out do out[j] = nil end
  return math.min(count, max)
end

-- The grouped list's debuff flags and full durations, by rune name (game objects read by field).
local function readGroups()
  tInfoBy = {}
  local ok, list = pcall(ShroudGetTargetBuff)
  if not ok then return end
  for _, rune in ipairs(T.List(list)) do
    local name = T.Field(rune, "RuneName")
    if type(name) == "string" then
      local total = 0
      for _, e in ipairs(T.List(T.Field(rune, "Effects"))) do
        local td = T.Field(e, "TotalDuration")
        if type(td) == "number" and td > total then total = td end
      end
      tInfoBy[name] = { debuff = T.Field(rune, "IsDebuff") == true, total = total,
                        mine = T.Field(rune, "FromYou") == true }   -- API 47: any of its effects yours
    end
  end
end

function TG.IsEnabled() return tprefs.show == true end
function TG.GetShow() return tprefs.show == true end
function TG.GetGlue() return tprefs.glue ~= false end

-- In the Toolbelt right now (the setting, and the buff bar switched on).
function TG.Glued() return tprefs.show == true and tprefs.glue ~= false and T.BuffBar.IsEnabled() end

-- In the Toolbelt with the health bars there too: Toolbox.Hud puts the row under both columns, so the
-- target's bars start at the health bars' left end (owner, 2026-09-29). Otherwise, in the Toolbelt, it is
-- the buff column's last row.
function TG.Below() return TG.Glued() and T.Hud.IsGlued() end

-- The buff column's last row (in the Toolbelt, the health bars not).
function TG.InBuffColumn() return TG.Glued() and not TG.Below() end

-- For Toolbox.Hud: built by it on its own strip, or under the Toolbelt's columns (Below).
function TG.Wanted() return tprefs.show == true and (not TG.Glued() or TG.Below()) end

function TG.Place()
  if TG.Mirrored() then return "left" end
  if tprefs.place == "bottom" then return "bottom" end
  return "top"
end
function TG.GetPlace() return tprefs.place end

-- One "Mirrored" setting (owner, 2026-09-29: "merge the two mirrored options"): in the Toolbelt with the
-- health bars there too (TG.Below), the target goes to the LEFT of them, mirrored; on its own strip, the
-- strip is mirrored. In the Toolbelt without the health bars there's nothing to mirror against: the Target
-- row place applies. On the left its space is always kept, so there is a blank area left of the bars with
-- no target (labelled TG.HINT while settings are open).
function TG.Mirrored() return tprefs.mirror == true and TG.Below() end

-- Above or to the left in the Toolbelt: the row keeps its space with no target (the strip is anchored at
-- its top-left grip, so anything appearing above or left of the bars would push them).
local function reserved() return (tprefs.place ~= "bottom" or TG.Mirrored()) and TG.Glued() end

-- Whether the row shows: a target, the settings window open (to place it), or its space kept.
local function wantRow() return tHas == true or T.Config.IsShown() or reserved() end

-- On its own strip with neither bars nor numbers, a target with no effects shows nothing: no strip (it would
-- be an empty grip). In the Toolbelt the row's kept space is the Toolbelt's business (reserved).
function TG.IsShown()
  if not (TG.Wanted() and wantRow()) then return false end
  if not TG.Glued() and not TG.InfoShown() and #tList == 0 and not T.Config.IsShown() then return false end
  return true
end

-- Cells the bars block takes (set when built; it depends on the health bars' size).
local tInfoCells = 1
local tBelow = false         -- ... and across both of its columns (TG.Below)
local tLeft = false          -- ... mirrored to the left of the health bars (TG.Mirrored)
local tRows = {}             -- the mirrored form's two bar rows (health, focus)
local tHint = nil            -- the Toolbelt forms' "Target" label in the kept space (settings open, no target)
local tRowH = {}             -- ... their heights, measured from the health bars' rows (V.RowHeights)
local tSyncUntil, tSyncAt = 0, -math.huge
TG.SYNC_FOR, TG.SYNC_EVERY = 5, 10   -- measure for this long after a build or resize, then this often

-- Cells the row takes in the Toolbelt (0 when hidden or not glued).
function TG.GluedCount()
  if not TG.Glued() or TG.Below() or not wantRow() then return 0 end
  return tInfoCells + #tList
end

-- The bars block's sizes for icon size s: just the bars, the length and thickness of the player's health
-- bars (V.Metrics: their Size and Bar length), in every form. Under the Toolbelt's columns (Below) the block
-- is as wide as the health bars' column, so the icons line up under the buffs.
local function infoLayout(s)
  local gap, cell = T.BuffBar.GAP, s + T.BuffBar.GAP
  local L = {}
  do
    local m = V.MetricsFor(tprefs.bars, tprefs.numbers, tprefs.bg)
    L.m = m
    L.barW = math.floor(V.GetWidth() * V.GetScale() / 100 + 0.5)
    L.hBar, L.fBar = m.barH, m.barH
    L.line, L.rowGap = m.line, m.rowGap
    L.contentW = m.contentW                      -- the bars and numbers shown, side by side (0: neither)
    -- each bar's row: a text line high with numbers, else the bar (2 px apart, as before)
    L.rowH = tprefs.numbers and m.line or (m.barH + 2 * m.edge)
    L.rowGapIn = tprefs.numbers and m.rowGap or 2
    -- the name line above the bars: a text line and a row gap (the bars block's width; at least 8 characters)
    L.nameH = TG.NameShown() and (m.line + L.rowGapIn) or 0
    L.h = math.max(s, L.nameH + 2 * L.rowH + L.rowGapIn)   -- taller than an icon only at a large Size
    if tLeft then
      -- a fixed block: the icons, then the bars (their rows as tall as the health bars' rows)
      L.w = L.contentW
      L.blockW = TG.SlotCount(true) * cell + L.contentW
      L.blockH = L.nameH + math.max(s, 2 * (m.line + m.rowGap))   -- the name on its own line over everything
      L.cells = 0
    elseif tBelow then
      L.w = math.max(L.contentW, (V.ContentSize()) + T.Hud.GAP - gap)
      L.cells = (L.w + gap) / cell                -- not whole cells: ContentSize adds the icons
    else
      L.cells = TG.InfoShown() and math.max(1, math.ceil((L.contentW + gap) / cell)) or 0
      L.w = math.max(0, L.cells * cell - gap)
    end
  end
  return L
end


-- Applies infoLayout to the built bars block (at build, and when a size changes).
local tBlockW, tBlockH = 0, 0
local tInfoH = 0             -- the bars block's height in the other forms (L.h)
local tNameH = 0             -- the name line's share of it (L.nameH)

-- Mirrored: copies the health bars' rows' laid-out heights to the target's two rows (their asked-for height
-- isn't what the game lays out), so each target bar sits level with the player's. Returns true on a change.
local function syncRows(s)
  local changed = false
  local h1, h2 = V.RowHeights()
  local gap = V.Metrics().rowGap
  for i, h in ipairs({ h1 or false, h2 or false }) do
    if h and tRows[i] and h ~= tRowH[i] then
      tRowH[i] = h
      tRows[i]:SetStyle{ height = h, minHeight = h, maxHeight = h, marginBottom = gap }
      changed = true
    end
  end
  if changed then
    tBlockH = tNameH + math.max(s, (tRowH[1] or 0) + (tRowH[2] or 0) + 2 * gap)
    tContent:SetStyle{ height = tBlockH, minHeight = tBlockH }
  end
  return changed
end
-- The numbers' look (style, colours, background class); mirrored they sit left of the bars, right-aligned.
local function styleNumbers(m)
  local bg = V.BackgroundNamed(tprefs.bg)
  local colors = { "@red", "@blue" }
  for i, t in ipairs(tText) do
    local _, color = V.ColorsFor(colors[i], false, bg, tprefs.bars)
    local label = V.NumberStyle(m, color)
    local wrap = V.WrapStyle(m, bg, tprefs.shade)
    if tLeft then
      label.textAlign = "right"
      wrap.marginLeft, wrap.marginRight = 0, m.gap
    end
    t.label:SetStyle(label)
    t.wrap:SetStyle(wrap)
    V.SwapBackgroundClass(t.label, bg)
  end
  tFlashing = {}                                 -- colours were reset: the poll re-applies a flash
end

-- The name line's look: the numbers' font, a line high, held to its width (a label left to grow ran past the strip
-- and was clipped there, owner 2026-10-19). Above the bars; mirrored, on its own line over the whole block (icons and
-- bars), right-aligned so it ends over the bars, and in the Toolbelt the columns beside it start that much lower
-- (TG.TopRoom, Hud.Refresh) so the bars stay level with yours (owner, same day). Not cut by Toolbox: the game's own
-- "..." only past the line's width.
local function styleName(L)
  if not tName then return end
  local w = math.max(tLeft and L.blockW or L.w, 0)
  tNameH = L.nameH
  local gap = L.nameH > 0 and (L.nameH - L.m.line) or 0
  tName:SetStyle{ fontSize = L.m.font, width = w, minWidth = w, maxWidth = w, height = L.m.line,
    minHeight = L.m.line, maxHeight = L.m.line, marginTop = 0, marginBottom = gap, marginLeft = 0,
    marginRight = 0, paddingTop = 0, paddingBottom = 0, paddingLeft = 0, paddingRight = 0, whiteSpace = "nowrap",
    textAlign = tLeft and "right" or "left" }
  T.SetVisible(tName, L.nameH > 0)
end

-- Mirrored with the name on: how far the Toolbelt's columns beside the block start lower (its name line), else 0.
function TG.TopRoom()
  if tLeft and tContent and tName then return tNameH end
  return 0
end

local function styleInfo(s)
  local L = infoLayout(s)
  tInfoCells = L.cells
  styleNumbers(L.m)
  styleName(L)
  T.SetVisible(tLooks[1].el, tprefs.bars)
  T.SetVisible(tText[1].wrap, tprefs.numbers)
  if tLeft then
    tBlockW, tBlockH = L.blockW, L.blockH
    tInfo:SetStyle{ width = L.w, marginRight = 0 }
    for _, r in ipairs(tRows) do
      r:SetStyle{ width = L.w, height = L.line, minHeight = L.line, maxHeight = L.line, marginBottom = L.rowGap }
    end
    -- turned 180: fills from the right, a mirror of the player's bars
    T.Window.SizeLookBar(tLooks[1], L.barW, L.hBar, 180)
    T.Window.SizeLookBar(tLooks[2], L.barW, L.hBar, 180)
    if tContent then tContent:SetStyle{ width = tBlockW, minWidth = tBlockW, height = tBlockH, minHeight = tBlockH } end
    if tBody then tBody:SetStyle{ width = tBlockW, minWidth = tBlockW } end
    tRowH, tSyncUntil = {}, T.Now() + TG.SYNC_FOR  -- measure the health bars' rows again
    return
  end
  tInfoH = L.h
  -- with neither bars nor numbers it takes no space (hidden), except under the Toolbelt's columns, where its
  -- blank width keeps the icons under the buffs
  tInfo:SetStyle{ width = L.w, height = L.h, marginRight = (TG.InfoShown() or tBelow) and T.BuffBar.GAP or 0 }
  for i, r in ipairs(tRows) do
    r:SetStyle{ height = L.rowH, minHeight = L.rowH, maxHeight = L.rowH, marginBottom = i == 1 and L.rowGapIn or 0 }
  end
  T.Window.SizeLookBar(tLooks[1], L.barW, L.hBar)
  T.Window.SizeLookBar(tLooks[2], L.barW, L.fBar)
  if tContent then tContent:SetStyle{ height = L.h, minHeight = L.h } end
end

-- The row: the bars block and the effect slots. The target strip's content, or a Toolbelt row.
function TG.BuildRow()
  local s = iconSize()
  tBelow = TG.inBuffBar ~= true and TG.Below()
  -- Every form has the same bars (owner, 2026-09-29: no name or percent on its own strip either; they're in
  -- the tooltip). Mirrored = the fixed mirrored block: left of the health bars in the Toolbelt, or the
  -- whole own strip.
  tLeft = (tBelow and TG.Mirrored()) or (not TG.Glued() and tprefs.mirror == true)
  local m0 = V.MetricsFor(tprefs.bars, tprefs.numbers, tprefs.bg)
  tLooks = { T.Window.LookBar({ id = "target_health", color = "@red", w = m0.barW, h = m0.barH }),
    T.Window.LookBar({ id = "target_focus", color = "@blue", w = m0.barW, h = m0.barH, visible = false }) }
  tHealth, tFocus = tLooks[1].bar, tLooks[2].bar
  tText = {}
  for i, key in ipairs({ "health", "focus" }) do
    local label = UI.Label{ id = "target_" .. key .. "_text", text = "", class = "text" }
    tText[i] = { label = label, wrap = UI.Row{ id = "target_" .. key .. "_wrap", visible = false,
                                               children = { label } } }
  end
  tRows = {}
  local bars = { tLooks[1].el, tLooks[2].el }
  for i = 1, 2 do
    local kids = { bars[i], tText[i].wrap }
    if tLeft then kids = { tText[i].wrap, bars[i] } end            -- mirrored: the number outside
    tRows[i] = UI.Row{ style = { alignItems = "center", justifyContent = tLeft and "end" or "start" },
      children = kids }
  end
  tName = UI.Label{ id = "target_name", text = "", class = "text", visible = false }
  if tLeft then
    tInfo = UI.Column{ id = "target_info", children = { tRows[1], tRows[2] } }   -- the name goes over the block
  else
    tInfo = UI.Column{ id = "target_info", style = { justifyContent = "center" },
      children = { tName, tRows[1], tRows[2] } }
  end
  styleInfo(s)
  local children = { tInfo }
  tHint = UI.Label{ id = "target_hint", text = TG.HINT, class = "dim", visible = false,
    style = { fontSize = math.max(9, math.floor(s * 0.4)), whiteSpace = "nowrap", marginRight = T.BuffBar.GAP } }
  tSlots = {}
  local mirrored = tLeft
  for i = 1, TG.SlotCount(mirrored) do
    local icon = UI.Image{ width = s, height = s, onClick = function() end }   -- a click handler: tooltips show
    local wedge = T.BuffBar.WedgeCarrier(s)
    local row = UI.Row{ visible = false, children = { icon, wedge },
      style = { width = s, height = s, marginRight = T.BuffBar.GAP, backgroundColor = "#00000066",
                borderWidth = 0, borderColor = "@red" } }
    tSlots[i] = { row = row, icon = icon, wedge = wedge }
    if mirrored then table.insert(children, 1, row) else children[#children + 1] = row end   -- mirrored: outward
  end
  if tHint then table.insert(children, 1, tHint) end
  if tLeft then       -- a fixed block, its contents against the health bars (right), its name line on top
    tBody = UI.Row{ id = "target_body", style = { alignItems = "start", justifyContent = "end", width = tBlockW,
      minWidth = tBlockW }, children = children }
    tContent = UI.Column{ id = "target", visible = false, style = { alignItems = "end", width = tBlockW,
      minWidth = tBlockW, height = tBlockH, minHeight = tBlockH }, children = { tName, tBody } }
  else
    tBody = nil
    tContent = UI.Row{ id = "target", visible = false, style = { alignItems = "center", height = tInfoH,
      minHeight = tInfoH }, children = children }
  end
  tShownCount, tHas, tId, tCount, tGroupAt = nil, nil, nil, nil, -math.huge
  diffFor = nil
  return tContent
end

function TG.BuildContent()
  TG.inBuffBar = false
  return TG.BuildRow()
end

-- For Toolbox.Hud (and BB.Unbuilt when in the Toolbelt): the row was destroyed; the poll skips it.
function TG.Unbuilt()
  tContent, tInfo, tHealth, tFocus, tHint, tName, tBody, TG.inBuffBar = nil, nil, nil, nil, nil, nil, nil, false
  tSlots, tRows, tText, tShownCount, tLooks = {}, {}, {}, nil, {}
end

function TG.ContentSize()
  if tLeft and tContent then return tBlockW, tBlockH end
  local cell = iconSize() + T.BuffBar.GAP
  return math.ceil((tInfoCells + #tList) * cell), math.max(iconSize(), tInfoH)
end

-- Pixels the row is taller than an icon (numbers at a large Size): the buff bar adds them to its strip
-- when the row is in its column.
function TG.ExtraHeight()
  if not tContent or TG.GluedCount() == 0 then return 0 end
  return math.max(0, tInfoH - iconSize())
end

-- A size changed (the buff bar's icon size, or the health bars' Size / Bar length): resized in place
-- (sliders fire many changes; rebuilding each time would hit the element-creation cap), then re-fitted.
function TG.ApplySize()
  if not tContent then return end
  local s = iconSize()
  styleInfo(s)
  for _, slot in ipairs(tSlots) do
    slot.row:SetStyle{ width = s, height = s }
    slot.icon:SetSize(s, s)
    T.BuffBar.SizeWedge(slot, s)
  end
  tShownCount = nil
  TG.Poll(false)
  if TG.Glued() and not TG.Below() then T.BuffBar.Tick() else T.Hud.Refresh() end
end

-- Test flash: both bars flash for V.PREVIEW_SECONDS whatever the values (with no target, the empty health
-- bar shown while settings are open). Returns false (and says why) when the target HUD is off.
local tPreviewUntil = -math.huge
function TG.PreviewFlash()
  if not tprefs.show then
    T.Print("Show the target HUD first (/" .. T.commands[1] .. " target on), then test the flash.")
    return false
  end
  tPreviewUntil = T.Now() + V.PREVIEW_SECONDS
  T.Print("Flashing the target's bars for " .. V.PREVIEW_SECONDS .. " s...")
  return true
end

-- True while a value is below the target's flash threshold (and its flashing is on).
function TG.IsLow(current, fill)
  return tprefs.flash == true and type(current) == "number" and fill < tprefs.flashBelow / 100
end

-- Puts bar i (1 health, 2 focus) in its flash colours or back (only on a change).
local TG_COLORS = { "@red", "@blue" }
function TG.Flash(i, on)
  on = on == true
  if tFlashing[i] == on or not tText[i] then return end
  tFlashing[i] = on
  local barColor, textColor = V.ColorsFor(TG_COLORS[i], on, V.BackgroundNamed(tprefs.bg), tprefs.bars)
  local bar = tHealth
  if i == 2 then bar = tFocus end
  bar:SetColor(barColor)
  tText[i].label:SetStyle{ color = textColor }
end

-- Fills the effect slots from tList.
local function fillSlots()
  for i, slot in ipairs(tSlots) do
    local e = tList[i]
    if e then
      local tex = ShroudGetTargetBuffIcon(e.index)
      if tex ~= slot.tex then
        slot.tex = tex
        if type(tex) == "number" and tex >= 0 then slot.icon:SetTexture(tex) end
      end
      T.SetVisible(slot.icon, type(tex) == "number" and tex >= 0)
      if e.debuff ~= slot.debuff then
        slot.debuff = e.debuff
        slot.row:SetStyle{ borderWidth = e.debuff and 2 or 0 }
      end
      if e.name ~= slot.name then
        slot.name = e.name
        T.BuffBar.SetTimer(slot, nil)                  -- a new effect in this slot: its own wedge
      end
      local tip = T.BuffBar.EffectTooltip(e, ShroudGetTargetBuffTooltip)
      T.SetTooltip(slot.icon, (type(tip) == "string" and tip ~= "") and tip or e.name)
      T.BuffBar.SetTimer(slot, e.remaining, e.total)
    end
    T.SetVisible(slot.row, e ~= nil)
  end
end

-- API 48 (request 35): the difficulty the game shows by the color of a hostile creature's name ({ tier, rank, color
-- "#rrggbb" }, nil for a player, a friendly or neutral one, a corpse), read once a target as the reference asks. The
-- name line takes its color (the game's own, Options and theme included), else the theme's text color.
TG.NAME_COLOR = "@text"
function TG.Difficulty(id)
  if type(ShroudGetTargetDifficulty) ~= "function" then return nil end
  if id ~= diffFor then
    diffFor = id
    local ok, d = pcall(ShroudGetTargetDifficulty)
    local tier, color = ok and T.Field(d, "tier"), ok and T.Field(d, "color")
    diff = nil
    if type(tier) == "string" and type(color) == "string" and color:find("^#%x%x%x%x%x%x$") then
      diff = { tier = tier, color = color }
    end
  end
  return diff
end

-- With "Leave out your pet": whether the target is your pet, checked when the target changes and every
-- TG.GROUP_EVERY s (ShroudGetPetInfo makes a table per call: not every poll).
local petFor, petAt, petIs = nil, -math.huge, false
local function targetIsPet()
  if not tprefs.hidePet then return false end
  local id, now = ShroudGetTargetId(), T.Now()
  if id ~= petFor or now - petAt >= TG.GROUP_EVERY then
    petFor, petAt = id, now
    local ok, pet = pcall(ShroudGetPetInfo)
    petIs = ok and TG.IsPet(ShroudGetTargetName(), ShroudGetTargetMaxHealth(), pet) or false
  end
  return petIs
end

-- Reads the target and updates the row. `force`: re-read the grouped list too.
function TG.Poll(force)
  if not tContent then return end
  local t0 = T.PerfT()
  local has = tprefs.show == true and ShroudHasTarget() == true and not targetIsPet()
  T.PerfAdd("target:has a target", t0)
  local s = iconSize()
  if has then
    local id = ShroudGetTargetId()
    local n = ShroudGetTargetBuffCount()
    if type(n) ~= "number" or n < 0 then n = 0 end
    local now = T.Now()
    if force or id ~= tId or n ~= tCount or now - tGroupAt >= TG.GROUP_EVERY then
      tId, tCount, tGroupAt = id, n, now
      readGroups()
    end
    for i = 1, n do
      local r = tRaw[i] or {}
      tRaw[i] = r
      r.index = i - 1
      r.name = ShroudGetTargetBuffName(i - 1)
      local left = ShroudGetTargetBuffTimeRemaining(i - 1)
      r.remaining = (type(left) == "number" and left > 0) and left or 0
    end
    TG.Collect(tRaw, n, tInfoBy, tList, #tSlots, tprefs.effects == "debuffs",
      tprefs.effects == "mine" and TG.HasMine())
    local cur, max = ShroudGetTargetCurrentHealth(), ShroudGetTargetMaxHealth()
    local hidden, dead = ShroudIsTargetHealthHidden() == true, ShroudIsTargetDead() == true
    local pct = TG.HealthText(cur, max, hidden, dead)
    local name = TG.Name(ShroudGetTargetName())
    local fill = 0
    if not dead and type(cur) == "number" and type(max) == "number" and max > 0 then
      fill = math.max(0, math.min(1, cur / max))
    end
    T.SetValue(tHealth, fill)
    local fcur, fmax = ShroudGetTargetCurrentFocus(), ShroudGetTargetMaxFocus()
    local hasFocus = type(fmax) == "number" and fmax > 0 and type(fcur) == "number"
    T.SetVisible(tLooks[2].el, hasFocus and tprefs.bars)
    T.SetVisible(tText[2].wrap, hasFocus and tprefs.numbers)
    local ffill = hasFocus and math.max(0, math.min(1, fcur / fmax)) or 0
    if hasFocus then T.SetValue(tFocus, ffill) end
    if tprefs.numbers then
      T.SetText(tText[1].label, TG.NumberText(cur, max, hidden, dead))
      if hasFocus then T.SetText(tText[2].label, TG.NumberText(fcur, fmax)) end
    end
    local phase = math.floor(T.Now() / TG.FLASH_HALF) % 2 == 1
    local preview = T.Now() < tPreviewUntil
    TG.Flash(1, phase and (preview or (not dead and not hidden and TG.IsLow(cur, fill))))
    TG.Flash(2, phase and hasFocus and (preview or TG.IsLow(fcur, ffill)))
    local tip = name .. (hidden and "\nHealth hidden" or ((type(cur) == "number" and type(max) == "number"
      and max > 0) and string.format("\nHealth %s / %s (%s)", T.FormatNumber(cur), T.FormatNumber(max), pct) or ""))
      .. (hasFocus and string.format("\nFocus %s / %s", T.FormatNumber(fcur), T.FormatNumber(fmax)) or "")
      .. (dead and "\nDead" or "")
    local d = TG.Difficulty(ShroudGetTargetId())
    if d then tip = tip .. "\nDifficulty: " .. d.tier end
    T.SetTooltip(tInfo, tip)
    if tName and tNameH > 0 then
      T.SetText(tName, TG.FitName(ShroudGetTargetName()))
      T.SetStyle(tName, { color = d and d.color or TG.NAME_COLOR })
    end
  else
    for j = 1, #tList do tList[j] = nil end
    T.SetValue(tHealth, 0)
    T.SetVisible(tLooks[2].el, false)
    T.SetVisible(tText[2].wrap, false)
    T.SetText(tText[1].label, "--")
    TG.Flash(1, T.Now() < tPreviewUntil and math.floor(T.Now() / TG.FLASH_HALF) % 2 == 1)   -- Test flash
    TG.Flash(2, false)
    T.SetTooltip(tInfo, "Your target's health and effects show here")
    if tName then T.SetText(tName, "") end
    tId, tCount = nil, nil
  end
  fillSlots()
  if tLeft then
    local now = T.Now()
    if now < tSyncUntil or now - tSyncAt >= TG.SYNC_EVERY then
      tSyncAt = now
      if syncRows(s) then tShownCount = nil end      -- re-fit the strip below
    end
  end
  local show = has or T.Config.IsShown() or reserved()
  T.SetVisible(tContent, show)
  -- kept space only: empty, not a bar at 0; with neither bars nor numbers, only as the blank under the columns
  T.SetVisible(tInfo, (has or T.Config.IsShown()) and (TG.InfoShown() or tBelow))
  if tHint then T.SetVisible(tHint, not has and T.Config.IsShown()) end   -- names the blank area while placing
  local cells = show and (tInfoCells + #tList) or 0
  if has ~= tHas or cells ~= tShownCount then
    tHas, tShownCount = has, cells
    if TG.Glued() and not TG.Below() then T.BuffBar.Tick() else T.Hud.Refresh() end
  end
end

-- In the Toolbelt: "top" (above the buffs) or "bottom" (under everything); "left" is the Mirrored setting
-- (kept for the command). Returns false for anything else.
function TG.SetPlace(where)
  if where == "left" then
    TG.SetMirror(true)
    return true
  end
  if where ~= "top" and where ~= "bottom" then return false end
  tprefs.place = where
  tSave()
  if TG.Glued() then T.Hud.Build() end
  TG.Poll(true)
  T.BuffBar.Tick()
  T.Config.Sync()
  return true
end

-- How many effect slots to build: none with effects "none"; else the Most icons setting, or by default
-- TG.SLOTS (TG.LEFT_SLOTS mirrored, whose width is always kept).
function TG.SlotCount(mirrored)
  if tprefs.effects == "none" then return 0 end
  if tprefs.icons then return tprefs.icons end
  return mirrored and TG.LEFT_SLOTS or TG.SLOTS
end

function TG.GetEffects()
  if tprefs.effects == "mine" and not TG.HasMine() then return "all" end   -- saved on a newer client
  return tprefs.effects
end
function TG.GetIcons() return tprefs.icons or (TG.Mirrored() and TG.LEFT_SLOTS or TG.SLOTS) end

-- A slot count change means other elements: rebuilt (rare; player actions only).
local function rebuildTarget()
  if not tprefs.show then return end
  T.Hud.Build()
  TG.Poll(true)
  T.BuffBar.Tick()
end

-- Said when a change would leave the target HUD showing nothing (see tSetPart).
local NOTHING = "The target HUD would show nothing (no bars, no numbers, no effects); switch it off instead."

-- "all", "debuffs", "mine" (API 47) or "none". Returns false for anything else.
function TG.SetEffects(which)
  local valid = false
  for _, key in ipairs(TG.EffectChoices()) do if key == which then valid = true end end
  if not valid then return false end
  if which == "none" and not TG.InfoShown() then
    T.Print(NOTHING)
    T.Config.Sync()
    return true                    -- a valid choice, refused (said in chat)
  end
  local was = TG.SlotCount(false)
  tprefs.effects = which
  tSave()
  if TG.SlotCount(false) ~= was then rebuildTarget() else TG.Poll(true) end
  T.Config.Sync()
  return true
end

-- 1..TG.SLOTS. Returns false for anything else.
function TG.SetIcons(n)
  if type(n) ~= "number" or n ~= math.floor(n) or n < 1 or n > TG.SLOTS then return false end
  tprefs.icons = n
  tSave()
  rebuildTarget()
  T.Config.Sync()
  return true
end

-- The look (the health bars' options, the target's own): restyled in place, then re-fitted.
local function applyLook()
  tSave()
  TG.ApplySize()
  T.Config.Sync()
end

function TG.GetShowBars() return tprefs.bars end
function TG.GetShowText() return tprefs.numbers end

-- Bars / numbers on or off; refuses to switch off the last one (as the health bars do). True when it took.
-- Whether the bars block shows anything (bars or numbers). With neither, the row is just the effect icons.
function TG.InfoShown() return tprefs.bars or tprefs.numbers end

-- Bars and numbers can both be off (just the effects: owner, 2026-10-01), but not with effects "none" too:
-- nothing would show. True when it took.
local function tSetPart(key, on)
  local other = tprefs.bars
  if key == "bars" then other = tprefs.numbers end
  if not on and not other and tprefs.effects == "none" then
    T.Print(NOTHING)
    T.Config.Sync()
    return false
  end
  tprefs[key] = on == true
  applyLook()
  return true
end
function TG.SetShowBars(on) return tSetPart("bars", on) end
-- The name line above the bars (shown with the bars or the numbers: it's part of their block).
function TG.GetShowName() return tprefs.name == true end
function TG.NameShown() return tprefs.name == true and TG.InfoShown() end
function TG.SetShowName(on)
  tprefs.name = on == true
  applyLook()
end
function TG.SetShowText(on) return tSetPart("numbers", on) end

function TG.GetBackground() return V.BackgroundNamed(tprefs.bg).name end
function TG.GetShade() return T.ShadeOf(tprefs.shade) end
-- The Dark panel's strength (0..T.SHADE_MAX %), set in place.
function TG.SetShade(n)
  if type(n) ~= "number" or T.ShadeOf(n) ~= n then return false end
  tprefs.shade = n
  applyLook()
  return true
end
-- None, Dark or Light (any case). Returns false for anything else.
function TG.SetBackground(name)
  local found = nil
  for _, bg in ipairs(V.BACKGROUNDS) do
    if bg.name:lower() == tostring(name or ""):lower() then found = bg end
  end
  if not found then return false end
  tprefs.bg = found.name
  applyLook()
  return true
end

-- "Leave out your pet": your own pet as the target (the game picks it once the fight is over) shows as
-- no target.
function TG.GetHidePet() return tprefs.hidePet == true end
function TG.SetHidePet(on)
  tprefs.hidePet = on == true
  tSave()
  petFor = nil                         -- check again now
  TG.Poll(true)
  T.Config.Sync()
end

function TG.GetFlash() return tprefs.flash == true end
function TG.SetFlash(on)
  tprefs.flash = on == true
  tSave()
  TG.Poll(false)
  T.Config.Sync()
end

function TG.GetFlashBelow() return tprefs.flashBelow end
function TG.SetFlashBelow(n)
  if type(n) ~= "number" or n ~= math.floor(n) or n < V.FLASH_MIN or n > V.FLASH_MAX then return false end
  tprefs.flashBelow = n
  tSave()
  T.Config.Sync()
  return true
end

-- Mirrored: left of the health bars in the Toolbelt, or a mirrored own strip (see TG.Mirrored).
function TG.GetMirror() return tprefs.mirror == true end
function TG.SetMirror(on)
  tprefs.mirror = on == true
  tSave()
  if tprefs.show then T.Hud.Build() end        -- rebuilt the new way, wherever it is
  TG.Poll(true)
  T.BuffBar.Tick()
  T.Config.Sync()
end
-- Whether Mirrored does anything where the target is now (not in the Toolbelt without the health bars).
function TG.CanMirror() return not TG.Glued() or TG.Below() end

-- ShroudOnTargetChanged (core.lua): a new target, or none.
function TG.OnTargetChanged()
  TG.Poll(true)
end

function TG.GetSavedPosition() return tprefs.x, tprefs.y end
function TG.SavePosition(x, y)
  if x ~= tprefs.x or y ~= tprefs.y then
    tprefs.x, tprefs.y = x, y
    tSave()
  end
end

local targetMover = T.Hud.MoverFor("target", TG.HOME)
TG.GetPosition, TG.MoveTo, TG.Nudge, TG.ResetPosition = targetMover.Get, targetMover.MoveTo, targetMover.Nudge,
  targetMover.Reset

function TG.Init()
  local saved = T.ReadSaved("target")
  tprefs = defaultPrefs()
  if type(saved) == "table" then
    tprefs.show = saved.show == true
    tprefs.glue = saved.glue ~= false
    if saved.place == "bottom" then tprefs.place = "bottom" end
    tprefs.mirror = saved.mirror == true or saved.place == "left"   -- beta 7 saved the mirror as place "left"
    if saved.effects == "debuffs" or saved.effects == "none" or saved.effects == "mine" then
      tprefs.effects = saved.effects             -- "mine" on an older client shows them all (TG.Poll)
    end
    if type(saved.icons) == "number" and saved.icons >= 1 and saved.icons <= TG.SLOTS then
      tprefs.icons = math.floor(saved.icons)
    end
    if type(saved.x) == "number" and type(saved.y) == "number" then tprefs.x, tprefs.y = saved.x, saved.y end
    tprefs.bars = saved.bars ~= false
    tprefs.numbers = saved.numbers == true
    tprefs.name = saved.name == true
    if not tprefs.bars and not tprefs.numbers and tprefs.effects == "none" then tprefs.bars = true end
    tprefs.bg = V.BackgroundNamed(saved.bg).name
    if type(saved.shade) == "number" then tprefs.shade = T.ShadeOf(saved.shade) end
    tprefs.flash = saved.flash == true
    tprefs.hidePet = saved.hidePet ~= false             -- on by default (owner, 2026-10-02)
    local fb = saved.flashBelow
    if type(fb) == "number" and fb >= V.FLASH_MIN and fb <= V.FLASH_MAX then tprefs.flashBelow = math.floor(fb) end
  end
  tList, tRaw, tInfoBy = {}, {}, {}
  T.Hud.Register("target", TG)
  T.RegisterPeriodic(TPERIODIC, function()
    TG.Poll(false)
  end, TG.POLL, true)
end

-- Shows the target HUD, or not.
function TG.SetShow(on)
  tprefs.show = on == true
  tSave()
  if TG.Glued() or not on then T.Hud.Build() else T.Hud.Build(true) end
  TG.Poll(true)
  T.Config.Sync()
end

-- In the Toolbelt (its last row), or its own strip.
function TG.SetGlue(on)
  tprefs.glue = on == true
  tSave()
  T.Hud.Build()
  TG.Poll(true)
  T.BuffBar.Tick()
  T.Config.Sync()
end

-- /toolbox target debug: what the game reports for the target (and your pet, for "Leave out your pet").
function TG.DebugLines()
  local lines = {}
  local okPet, pet = pcall(ShroudGetPetInfo)
  if okPet and pet ~= nil then
    lines[#lines + 1] = string.format("Your pet: \"%s\" (compared as \"%s\"), health %s / %s%s; leave out: %s",
      (tostring(T.Field(pet, "Name")):gsub("\n", "\\n")), TG.BaseName(T.Field(pet, "Name")),
      tostring(T.Field(pet, "CurrentHealth")), tostring(T.Field(pet, "MaxHealth")),
      T.Field(pet, "isSummon") == true and " (summoned)" or "", tprefs.hidePet and "on" or "off")
    if ShroudHasTarget() then
      lines[#lines + 1] = "The target is your pet: "
        .. (TG.IsPet(ShroudGetTargetName(), ShroudGetTargetMaxHealth(), pet) and "yes" or "no")
    end
  else
    lines[#lines + 1] = "No pet out (ShroudGetPetInfo nil)."
  end
  if not ShroudHasTarget() then
    lines[1] = "No target (ShroudHasTarget false). Setting: " .. (tprefs.show and "on" or "off")
      .. (TG.Glued() and ", in the Toolbelt" or (tprefs.show and ", own strip" or "")) .. "."
    return lines
  end
  lines[#lines + 1] = string.format("Target \"%s\" (id %s): health %s / %s%s%s, focus %s / %s",
    (tostring(ShroudGetTargetName()):gsub("\n", "\\n")),
    tostring(ShroudGetTargetId()), tostring(ShroudGetTargetCurrentHealth()), tostring(ShroudGetTargetMaxHealth()),
    ShroudIsTargetHealthHidden() and " (hidden)" or "", ShroudIsTargetDead() and " (dead)" or "",
    tostring(ShroudGetTargetCurrentFocus()), tostring(ShroudGetTargetMaxFocus()))
  local n = ShroudGetTargetBuffCount()
  lines[#lines + 1] = "Effects (flat): " .. tostring(n)
  for i = 0, math.min((tonumber(n) or 0), 20) - 1 do
    local name = ShroudGetTargetBuffName(i)
    local info = tInfoBy[name]
    lines[#lines + 1] = string.format("  %d %s: %s s left, icon %s%s%s", i, tostring(name),
      tostring(ShroudGetTargetBuffTimeRemaining(i)), tostring(ShroudGetTargetBuffIcon(i)),
      info and info.debuff and ", debuff" or "", info and info.total > 0 and (", of " .. info.total .. " s") or "")
  end
  return lines
end

-- ===========================================================================
-- Toolbox.Party: the Party Toolbelt (/toolbox party)
-- ===========================================================================
-- Owner, 2026-10-18 (1.10.0's party manager): a strip of its own, never joined to the player's Toolbelt, so a healer
-- keeps their Toolbelt for themselves and watches the party here. A row per member: the name (the lowest health's in
-- red), a health and a focus bar, and "73%" (or "dead", "away", "offline"); a member out of your scene is dimmed
-- (the game knows vitals only in your scene). Party order (default) or lowest health first, only during combat, and
-- yourself left out by default. Rows for PT.MAX members (the game's party is 12 today; the owner expects a raise).
--
-- Only from Lua API 55 (PT.API; owner, 2026-10-27: the party manager isn't for older clients): read every PT.POLL s
-- and on ShroudOnPartyChanged (core.lua) with API 45's ShroudGetParty (one call: online, scene, dead, leader), and
-- API 46's ShroudGetPartyMemberRange for a member within the reach set (`reach` m, a heal's; out of it the row is
-- dimmed less, PT.FAR). Out of a party only the member count is read. The rows are a pool grown PT.ROWS_STEP at a time
-- (a rebuild), shown or hidden as members come and go; values set only on a change.
-- Saved var "party": { show = bool (default false), combatOnly = bool, self = bool (yourself shown; default false),
-- sort = "party" / "health", width = PT.WIDTH_MIN..PT.WIDTH_MAX (bar length), numbers = bool (default true),
-- reach = a PT.REACH_CHOICES value (0: off), shade = 0..90, x, y }.
-- Effects (owner, 2026-10-18): after the bars, icons with the game's wedge: every debuff (`debuffs`, default on), then
-- the buffs the player watches (`watch`: name parts; the API 47 `mine`: only the copies you cast, FromYou), debuffs
-- first, then the soonest to end, at most `icons` a row. ShroudGetPartyMemberBuffs (a table per rune a call) is read
-- for PT.BUFF_READS members a poll in turn (every member about every 2 s in a party of 12), the time left counted down
-- between reads. Saved too: debuffs = bool, watch = { name parts, <= PT.WATCH_MAX }, mine = bool,
-- icons = 0..PT.ICONS_MAX, iconSize = PT.ICON_MIN..PT.ICON_MAX.

local PT = {}
Toolbox.Party = PT

PT.PAGE = "Party"
PT.FRAME_ID = "toolbox_party"
PT.HOME = { 40, 560 }
PT.POLL = 0.5
PT.MAX = 16                    -- members at most (12 in the game's party today)
PT.ROWS_STEP = 4               -- the row pool grows this many at a time
PT.WIDTH_MIN, PT.WIDTH_MAX, PT.WIDTH_DEFAULT = 40, 300, 120
PT.NAME_CHARS = 13             -- the name column, in characters of the text size
PT.API = 55                    -- the party manager's client (ShroudGetParty is API 45, its range 46)
PT.DIM = 0.4                   -- a member out of your scene
PT.FAR = 0.7                   -- ... in it but out of reach
PT.REACH_CHOICES = { { 0, "Off" }, { 20, "20 m" }, { 25, "25 m" }, { 30, "30 m" }, { 40, "40 m" }, { 50, "50 m" } }
PT.REACH_DEFAULT = 30
PT.SORTS = { "party", "health" }
PT.SORT_LABELS = { party = "Party order", health = "Lowest health first" }
PT.NAME_COLOR, PT.LOW_COLOR, PT.DEAD_COLOR = "@text", "@red", "@text-bright"
PT.ICONS_MAX, PT.ICONS_DEFAULT = 6, 4
PT.ICON_MIN, PT.ICON_MAX, PT.ICON_DEFAULT = 14, 40, 20
PT.ICON_GAP = 2
PT.WATCH_MAX = 12
PT.BUFF_READS = 3               -- members whose effects are read a poll
PT.HINT = "Not in a party"     -- the first row while settings are open and there's no party

local PPERIODIC = "toolbox_party"
local pprefs = { show = false }
local members = {}             -- the party as last read: reused tables, PT.ReadParty's shape
local memberCount = 0
local order = {}               -- members shown, in the strip's order
local shownCount = 0
local pContent = nil
local rowEls = {}              -- i -> { row, name, hp, focus, text, last = { ... } }
local builtRows = 0
local wasWanted, wasShown = false, false
local effBy = {}               -- plain name -> { n, list = { { name, icon, debuff, left, total, mine } }, at }
local effCursor = 0            -- the next member (in `order`) whose effects are read
local flashPhase = false       -- a low member's health bar: bright every other poll
local lowNow = {}              -- plain name -> true while below the alert level (told once; PT.CheckLow)
local nameSet, selfKey = {}, nil   -- combat.lua's party view: lower plain name -> plain name, and yours
local wasDead = {}             -- plain name -> true while the game says dead (a death told once to combat.lua)

local function pSave() T.Save("party", pprefs) end
local function pWidth() return pprefs.width or PT.WIDTH_DEFAULT end
local function pSort() return pprefs.sort or "party" end
local function pIcons() return pprefs.icons or PT.ICONS_DEFAULT end
local function pIconSize() return pprefs.iconSize or PT.ICON_DEFAULT end
local function effectsOn() return pIcons() > 0 and (pprefs.debuffs ~= false or #(pprefs.watch or {}) > 0) end

-- The sizes, from the General text size (pure but for it).
function PT.Metrics()
  local font = T.Window.GetFont()
  local line = math.ceil(font * 1.15) + 1
  local m = { font = font, line = line, gap = math.max(3, math.floor(font / 3)), barW = pWidth(),
              hpH = math.max(4, math.floor(line * 0.55 + 0.5)), foH = math.max(3, math.floor(line * 0.3 + 0.5)),
              nameW = math.ceil(font * 0.6 * PT.NAME_CHARS), textW = pprefs.numbers ~= false and math.ceil(font * 3.6)
                or 0, rowGap = 2 }
  m.rowW = m.nameW + m.gap + m.barW + (m.textW > 0 and (m.gap + m.textW) or 0)
  m.icons, m.icon = 0, pIconSize()
  if effectsOn() then m.icons = pIcons() end
  if m.icons > 0 then
    m.rowW = m.rowW + m.gap + m.icons * (m.icon + PT.ICON_GAP)
    m.rowH = math.max(line, m.icon)
  else
    m.rowH = line
  end
  return m
end

local function num(v)
  if type(v) == "number" and v == v then return v end
  return nil
end

-- Reads the party into `out` (its tables reused): { slot, name (as the game gives it), plain (T.PlainName), online,
-- inScene, scene, leader, dead, hp, maxHp, focus, maxFocus, near (API 46 with a reach set: true / false; nil not asked
-- or not known) }. Returns how many. Out of a party (or on a client before PT.API) nothing but the member count.
function PT.ReadParty(out)
  if not PT.Has() then return 0 end
  local okC, count = pcall(ShroudGetPartyMemberCount)
  if not okC or type(count) ~= "number" or count < 1 then return 0 end
  local ok, rows = pcall(ShroudGetParty)
  if not ok or rows == nil then return 0 end
  local n = 0
  local reach = pprefs.reach or PT.REACH_DEFAULT
  local ranged = reach > 0 and type(ShroudGetPartyMemberRange) == "function"
  for _, r in ipairs(T.List(rows)) do
    if n >= PT.MAX + 1 then break end
    local name = T.Field(r, "name")
    if type(name) == "string" and name ~= "" then
      n = n + 1
      local m = out[n]
      if not m then
        m = {}
        out[n] = m
      end
      m.slot, m.name, m.plain = num(T.Field(r, "slot")) or (n - 1), name, T.PlainName(name)
      m.online, m.inScene = T.Field(r, "online") ~= false, T.Field(r, "inScene") == true
      m.scene, m.leader, m.dead = T.Field(r, "scene"), T.Field(r, "leader") == true, T.Field(r, "dead") == true
      m.hp, m.maxHp = num(T.Field(r, "health")), num(T.Field(r, "maxHealth"))
      m.focus, m.maxFocus = num(T.Field(r, "focus")), num(T.Field(r, "maxFocus"))
      if type(m.scene) ~= "string" then m.scene = nil end
      m.near = nil
      if ranged and m.inScene and m.slot ~= 0 then
        local okR, range = pcall(ShroudGetPartyMemberRange, m.slot, reach)
        if okR and range == "near" then m.near = true elseif okR and range == "far" then m.near = false end
      end
    end
  end
  return n
end


-- After every read: the names for combat.lua's party view (kept until the party changes), and a member newly dead
-- (API 45's flag) handed to it, which keeps their last hits.
local function afterRead()
  local changed = false
  for i = 1, memberCount do
    local m = members[i]
    if nameSet[m.plain:lower()] ~= m.plain then changed = true end
    if m.dead and m.inScene and not wasDead[m.plain] then
      wasDead[m.plain] = true
      T.Combat.PartyDied(m.plain:lower(), m.plain)
    elseif not m.dead and wasDead[m.plain] then
      wasDead[m.plain] = nil
    end
  end
  local count = 0
  for _ in pairs(nameSet) do count = count + 1 end
  if changed or count ~= memberCount then
    nameSet, selfKey = {}, nil
    for i = 1, memberCount do
      local m = members[i]
      nameSet[m.plain:lower()] = m.plain
      if m.slot == 0 then selfKey = m.plain:lower() end
    end
    -- Someone left (a join at the same time too): what was kept for them goes.
    for _, by in ipairs({ effBy, lowNow, wasDead }) do
      for name in pairs(by) do
        if nameSet[name:lower()] ~= name then by[name] = nil end
      end
    end
  end
end

-- Reads the party into `members` and keeps what follows from it (combat.lua's names and deaths).
local function readMembers()
  memberCount = PT.ReadParty(members)
  afterRead()
end

-- For combat.lua: the members by lower plain name (empty: no party; nil before API 55) and your own key.
function PT.Names()
  if not PT.Has() or memberCount == 0 then return nil, nil end
  return nameSet, selfKey
end

-- A member's health as a share (0..1), or nil when not known (away, offline). Pure.
function PT.Share(m)
  if not m.inScene or not m.hp or not m.maxHp or m.maxHp <= 0 then return nil end
  if m.dead then return 0 end
  return math.max(0, math.min(1, m.hp / m.maxHp))
end

local function sortByHealth(a, b)
  local sa, sb = PT.Share(a), PT.Share(b)
  local la, lb = sa ~= nil and not a.dead, sb ~= nil and not b.dead
  if la ~= lb then return la end                  -- the living in your scene first
  if la and sa ~= sb then return sa < sb end
  return a.slot < b.slot
end

-- The members shown, in order, into `out` (pure): yourself (slot 0) only with `self`; by `sort` ("health": the
-- living in your scene lowest first, then the rest in party order). Returns how many.
function PT.Order(list, n, self, sort, out)
  local k = 0
  for i = 1, n do
    local m = list[i]
    if self or m.slot ~= 0 then
      k = k + 1
      out[k] = m
    end
  end
  for i = #out, k + 1, -1 do out[i] = nil end
  if sort == "health" then table.sort(out, sortByHealth) end
  return k
end

-- The lowest-health member shown (alive, in your scene, below full), or nil. Pure.
function PT.Lowest(list, n)
  local low, lowShare = nil, 1
  for i = 1, n do
    local m = list[i]
    local s = PT.Share(m)
    if s and not m.dead and s < lowShare then low, lowShare = m, s end
  end
  return low
end

-- The text after the bars (pure): "73%", "dead", "away" (online, elsewhere) or "offline".
function PT.StateText(m)
  if m.dead then return "dead" end
  local s = PT.Share(m)
  if s then return math.floor(s * 100 + 0.5) .. "%" end
  if m.online == false then return "offline" end
  return "away"
end

local function whole(n) return T.FormatNumber(math.floor(n + 0.5)) end

-- The row's tooltip (pure): the name, leader, health and focus or where the member is.
function PT.Tooltip(m)
  local lines = { m.plain .. (m.leader and " (party leader)" or "") .. (m.slot == 0 and " (you)" or "") }
  if m.dead then
    lines[#lines + 1] = "Dead"
  elseif m.inScene and m.hp and m.maxHp then
    lines[#lines + 1] = "Health " .. whole(m.hp) .. " / " .. whole(m.maxHp)
    if m.focus and m.maxFocus and m.maxFocus > 0 then
      lines[#lines + 1] = "Focus " .. whole(m.focus) .. " / " .. whole(m.maxFocus)
    end
    if m.near == false then lines[#lines + 1] = "Out of reach (" .. (pprefs.reach or PT.REACH_DEFAULT) .. " m)" end
  elseif m.online == false then
    lines[#lines + 1] = "Offline"
  else
    lines[#lines + 1] = m.scene and ("In " .. m.scene) or "Not in this scene"
  end
  return table.concat(lines, "\n")
end

function PT.Has()
  return type(ShroudGetParty) == "function" and type(ShroudLuaApiVersion) == "number" and ShroudLuaApiVersion >= PT.API
end
PT.NEEDS = "Needs a newer game client (Lua API " .. PT.API .. ")"

function PT.InParty() return memberCount > 0 end
function PT.GetShow() return pprefs.show == true end

-- For Toolbox.Hud: a strip while switched on and in a party (or the settings window open, to place it).
function PT.Wanted() return pprefs.show == true and PT.Has() and (memberCount > 0 or T.Config.IsShown()) end
function PT.IsShown()
  if not PT.Wanted() then return false end
  if pprefs.combatOnly and not T.BuffBar.InCombatWindow() and not T.Config.IsShown() then return false end
  return true
end

-- Rows the pool needs for n members shown.
function PT.RowsFor(n)
  local rows = math.ceil(math.max(n, 1) / PT.ROWS_STEP) * PT.ROWS_STEP
  return math.min(PT.MAX, rows)
end

-- The member your target is attacking (owner, 2026-11-01, with the aggro list): their name led by PT.AGGRO_MARK, from
-- Toolbox.Aggro's read (API 54) while `aggro` is on (default); no element of its own (the stress test's margin).
PT.AGGRO_MARK = "> "
local aggroOn = nil            -- the lower plain name your target is attacking, at the last poll

local function rowStyle(m, i)
  return { alignItems = "center", height = m.rowH, minHeight = m.rowH, maxHeight = m.rowH,
           marginTop = i > 1 and m.rowGap or 0 }
end

-- A name matches a watched part (any case, anywhere in it). Pure.
function PT.Watched(name, watch)
  if type(name) ~= "string" then return false end
  local lower = name:lower()
  for _, part in ipairs(watch or {}) do
    if lower:find(part:lower(), 1, true) then return true end
  end
  return false
end

local function effectBefore(a, b)
  if a.debuff ~= b.debuff then return a.debuff end
  local la, lb = a.left > 0 and a.left or math.huge, b.left > 0 and b.left or math.huge
  if la ~= lb then return la < lb end
  return a.name < b.name
end

-- A member's runes (ShroudGetPartyMemberBuffs' list) into `out` (its tables reused), the ones shown: every debuff
-- (with `debuffs`), and buffs matching `watch` (with `mine`, only those you applied: API 47's FromYou, the time left
-- your own copy's), sorted (debuffs first, then the soonest to end), at most `max`. Returns how many. Pure.
function PT.CollectEffects(runes, out, debuffs, watch, mine, max)
  local n = 0
  for _, r in ipairs(T.List(runes)) do
    local name, debuff = T.Field(r, "RuneName"), T.Field(r, "IsDebuff") == true
    local want = false
    if type(name) == "string" and name ~= "" then
      if debuff then want = debuffs else want = PT.Watched(name, watch) end
    end
    local own = not debuff and mine
    if want and own and T.Field(r, "FromYou") ~= true then want = false end
    if want then
      local left, total = 0, 0
      for _, e in ipairs(T.List(T.Field(r, "Effects"))) do
        if not own or T.Field(e, "FromYou") == true then
          local cur = num(T.Field(e, "CurrentDuration")) or 0
          if cur > left then left, total = cur, num(T.Field(e, "TotalDuration")) or 0 end
        end
      end
      n = n + 1
      local x = out[n]
      if not x then
        x = {}
        out[n] = x
      end
      x.name, x.debuff, x.left, x.total = name, debuff, left, total
      x.icon, x.mine = num(T.Field(r, "IconId")) or -1, T.Field(r, "FromYou") == true
    end
  end
  for i = #out, n + 1, -1 do out[i] = nil end
  if n > 1 then table.sort(out, effectBefore) end
  for i = #out, max + 1, -1 do out[i] = nil end
  return math.min(n, max)
end

-- Reads the effects of the next PT.BUFF_READS members shown (in your scene), in turn.
local function readEffects()
  if not effectsOn() and #(pprefs.alertDebuffs or {}) == 0 then return end
  local reads, tries = 0, 0
  while reads < PT.BUFF_READS and tries < shownCount do
    tries = tries + 1
    effCursor = effCursor % shownCount + 1
    local mem = order[effCursor]
    local cache = effBy[mem.plain]
    if not cache then
      cache = { n = 0, list = {}, at = 0, had = {}, read = false }
      effBy[mem.plain] = cache
    end
    if mem.inScene then
      reads = reads + 1
      local ok, runes = pcall(ShroudGetPartyMemberBuffs, mem.slot)
      if ok and runes ~= nil then
        cache.n = 0
        if effectsOn() then
          cache.n = PT.CollectEffects(runes, cache.list, pprefs.debuffs ~= false, pprefs.watch, pprefs.mine == true,
            pIcons())
        end
        if mem.slot ~= 0 and PT.CheckDebuffs(mem.plain, runes, cache.had, not cache.read) > 0 then
          T.Notify.Check()
        end
        cache.read = true
      else
        cache.n = 0
      end
      cache.at = T.Now()
    else
      cache.n = 0
    end
  end
end

function PT.BuildContent()
  local m = PT.Metrics()
  builtRows = PT.RowsFor(shownCount)
  local rows, fxs = {}, {}
  for i = 1, builtRows do
    local kids = {
      UI.Label{ id = "pt_name_" .. i, text = "", class = "text", style = T.Window.TextStyle({ width = m.nameW,
        marginLeft = 0, marginRight = 0, whiteSpace = "nowrap", color = PT.NAME_COLOR }, m.font, 1) },
      UI.Column{ id = "pt_bars_" .. i, style = { marginLeft = m.gap, justifyContent = "center" }, children = {
        UI.Bar{ id = "pt_hp_" .. i, value = 0, color = "@red", style = { width = m.barW, height = m.hpH } },
        UI.Bar{ id = "pt_fo_" .. i, value = 0, color = "@blue", style = { width = m.barW, height = m.foH,
          marginTop = 1 } },
      } },
      UI.Label{ id = "pt_text_" .. i, text = "", class = "text", visible = m.textW > 0,
        style = T.Window.TextStyle({ width = math.max(m.textW, 1), marginLeft = m.gap, marginRight = 0,
          whiteSpace = "nowrap" }, m.font, 1) },
    }
    local fx = {}
    for j = 1, m.icons do        -- an effect: its icon (a click handler, so its tooltip shows) and the game's wedge
      local icon = UI.Image{ id = "pt_fxi_" .. i .. "_" .. j, width = m.icon, height = m.icon,
        onClick = function() end }
      local wedge = T.BuffBar.WedgeCarrier(m.icon)
      local row = UI.Row{ id = "pt_fx_" .. i .. "_" .. j, visible = false, style = { width = m.icon,
        height = m.icon, marginLeft = j == 1 and m.gap or PT.ICON_GAP, backgroundColor = "#00000066", borderWidth = 0,
        borderColor = "@red" }, children = { icon, wedge } }
      fx[j] = { row = row, icon = icon, wedge = wedge }
      kids[#kids + 1] = row
    end
    fxs[i] = fx
    rows[i] = UI.Row{ id = "pt_row_" .. i, visible = false, style = rowStyle(m, i), children = kids }
  end
  pContent = UI.Column{ id = "party", style = { backgroundColor = T.ShadeColor(T.ShadeOf(pprefs.shade)),
    borderRadius = 3, padding = 3 }, children = rows }
  rowEls = {}
  for i = 1, builtRows do
    rowEls[i] = { row = pContent:Find("pt_row_" .. i), name = pContent:Find("pt_name_" .. i),
                  hp = pContent:Find("pt_hp_" .. i), focus = pContent:Find("pt_fo_" .. i),
                  text = pContent:Find("pt_text_" .. i), fx = fxs[i], last = {} }
  end
  PT.Fill()
  return pContent
end

function PT.Unbuilt()
  pContent, rowEls, builtRows = nil, {}, 0
end

-- Rows shown (the hint's while settings are open with no party).
local function rowsShown() return math.max(math.min(shownCount, builtRows), PT.Wanted() and 1 or 0) end

function PT.ContentSize()
  local m = PT.Metrics()
  local n = rowsShown()
  return m.rowW + 6, math.max(1, n * m.rowH + math.max(0, n - 1) * m.rowGap) + 6
end

-- Sets row i from member mem (nil: hidden), touching only what changed.
local function setRow(i, mem, lowest)
  local r = rowEls[i]
  if not r then return end
  local last = r.last
  if not mem then
    if last.shown ~= false then
      last.shown = false
      r.row:SetVisible(false)
    end
    return
  end
  if last.shown ~= true then
    last.shown = true
    r.row:SetVisible(true)
  end
  local share = PT.Share(mem)
  local color = PT.NAME_COLOR
  if mem.dead then color = PT.DEAD_COLOR elseif mem == lowest then color = PT.LOW_COLOR end
  local shownName = mem.plain
  if aggroOn and mem.plain and mem.plain:lower() == aggroOn then shownName = PT.AGGRO_MARK .. mem.plain end
  if last.nameText ~= shownName then
    last.nameText = shownName
    r.name:SetText(shownName)
  end
  if last.color ~= color then
    last.color = color
    r.name:SetStyle{ color = color }
  end
  local hpV = share or 0
  if last.hpV ~= hpV then
    last.hpV = hpV
    r.hp:SetValue(hpV)
  end
  local flash = flashPhase and lowNow[mem.plain] == true
  if last.flash ~= flash then
    last.flash = flash
    r.hp:SetColor(flash and PT.FLASH_COLOR or "@red")
  end
  local foV = 0
  if mem.inScene and mem.focus and mem.maxFocus and mem.maxFocus > 0 then
    foV = math.max(0, math.min(1, mem.focus / mem.maxFocus))
  end
  if last.foV ~= foV then
    last.foV = foV
    r.focus:SetValue(foV)
  end
  local opacity = 1
  if not mem.inScene then opacity = PT.DIM elseif mem.near == false then opacity = PT.FAR end
  if last.opacity ~= opacity then
    last.opacity = opacity
    r.row:SetStyle{ opacity = opacity }
  end
  -- text and tooltip only when what they say changed
  if last.hp ~= mem.hp or last.maxHp ~= mem.maxHp or last.focus ~= mem.focus or last.maxFocus ~= mem.maxFocus
      or last.dead ~= mem.dead or last.online ~= mem.online or last.scene ~= mem.scene or last.leader ~= mem.leader
      or last.slot ~= mem.slot or last.tipFor ~= mem.plain or last.near ~= mem.near then
    last.hp, last.maxHp, last.focus, last.maxFocus = mem.hp, mem.maxHp, mem.focus, mem.maxFocus
    last.dead, last.online, last.scene, last.leader, last.slot = mem.dead, mem.online, mem.scene, mem.leader, mem.slot
    last.tipFor, last.near = mem.plain, mem.near
    r.text:SetText(PT.StateText(mem))
    local tip = PT.Tooltip(mem)
    r.hp:SetTooltip(tip)              -- one a row, on the health bar: every tooltip counts against the text budget
  end
end

-- Row i's effect icons from the member's last read (none for the hint or a member elsewhere), the time left counted
-- down since the read; touched only on a change (the wedge: BB.SetTimer's own slack).
local function fillEffects(i, mem)
  local r = rowEls[i]
  if not r or #r.fx == 0 then return end
  local cache = mem and mem.inScene and effBy[mem.plain]
  local n = cache and cache.n or 0
  local since = cache and (T.Now() - cache.at) or 0
  for j, slot in ipairs(r.fx) do
    local e = j <= n and cache.list[j] or nil
    if e then
      if e.icon ~= slot.tex then
        slot.tex = e.icon
        if e.icon >= 0 then slot.icon:SetTexture(e.icon) end
      end
      T.SetVisible(slot.icon, e.icon >= 0)
      if e.debuff ~= slot.debuff then
        slot.debuff = e.debuff
        slot.row:SetStyle{ borderWidth = e.debuff and 2 or 0 }
      end
      if e.name ~= slot.name then
        slot.name = e.name
        T.BuffBar.SetTimer(slot, nil)                -- another effect in this slot: its own wedge
      end
      if e.name ~= slot.tipName or e.mine ~= slot.mine then
        slot.tipName, slot.mine = e.name, e.mine
        slot.icon:SetTooltip(e.mine and not e.debuff and (e.name .. " (yours)") or e.name)   -- debuffs: the outline
      end
      local left = e.left > 0 and math.max(0.01, e.left - since) or 0
      T.BuffBar.SetTimer(slot, left, e.total)
    elseif slot.name then
      slot.name = nil
      T.BuffBar.SetTimer(slot, nil)
    end
    T.SetVisible(slot.row, e ~= nil)
  end
end

local HINT_MEMBER = { slot = -1, name = PT.HINT, plain = PT.HINT, inScene = false, online = true, leader = false,
                      dead = false, scene = "Shown while Settings is open, to place it" }

-- Puts the members in the rows (and the hint with no party while settings are open).
function PT.Fill()
  if not pContent then return end
  local lowest = PT.Lowest(order, shownCount)
  for i = 1, builtRows do
    local mem = order[i]
    if i > shownCount then mem = nil end
    if not mem and i == 1 and shownCount == 0 and PT.Wanted() then mem = HINT_MEMBER end
    setRow(i, mem, lowest)
    fillEffects(i, mem)
  end
end

-- Reads the party and updates the strip. From the periodic and ShroudOnPartyChanged.
function PT.Poll()
  if not pprefs.show then
    if wasWanted then
      wasWanted, wasShown = false, false
      T.Hud.Build(true)
    end
    return
  end
  readMembers()
  local before = shownCount
  shownCount = PT.Order(members, memberCount, pprefs.self == true, pSort(), order)
  local told = false
  for i = 1, shownCount do
    local _, new = PT.CheckLow(order[i])
    if new then told = true end
  end
  if told then T.Notify.Check() end
  flashPhase = not flashPhase
  local wanted = PT.Wanted()
  if wanted ~= wasWanted then
    wasWanted = wanted
    wasShown = PT.IsShown()
    T.Hud.Build(true)                  -- built (or taken down) with the rows it needs
    return
  end
  if not wanted then return end
  readEffects()
  aggroOn = nil
  if pprefs.aggro ~= false and memberCount > 0 then aggroOn = T.Aggro.AttackingNow() end
  if pContent and PT.RowsFor(shownCount) > builtRows then
    T.Hud.Rebuild("party")
    return
  end
  PT.Fill()
  local isShown = PT.IsShown()
  if before ~= shownCount or isShown ~= wasShown then
    wasShown = isShown
    T.Hud.Refresh()
  end
end

-- Comings and goings (owner, 2026-10-18): the "Party comings and goings" notification (docs.lua's N.SOURCES, key
-- "party"; transient like friends coming online: each change gets a running number, `seen` the last delivered).
-- Each reading is compared with the last (`known`, by plain name): a member joining or leaving the party, leaving
-- your scene (and where to) or coming into it, and going offline or back online only for a friend or guild member
-- (owner: their lists, read only for such a change). Your own scene change isn't the members': their scene changes
-- are left untold for PT.SCENE_QUIET s after a scene loads. The first reading (a start, a login) only sets the
-- baseline. Compared on ShroudOnPartyChanged only (every change told comes with it), while the source is on.
PT.SCENE_QUIET = 5
PT.EVENTS_KEEP = 20
local known = nil              -- plain name -> { online, inScene, scene }; nil: no baseline yet
local partyEvents = { n = 0, list = {} }
local quietUntil = -math.huge

-- The changes between `prev` (known's shape; nil = no baseline) and the members read (pure). `quiet`: leave scene
-- changes out; `isFriend(plain)`: a friend or guild member. Returns a list of lines (empty: none).
function PT.Changes(prev, list, n, quiet, isFriend)
  local lines = {}
  if prev == nil then return lines end
  local had = next(prev) ~= nil
  if n == 0 then
    if had then lines[1] = "You're no longer in a party." end
    return lines
  end
  if not had then
    local names = {}
    for i = 1, n do if list[i].slot ~= 0 then names[#names + 1] = list[i].plain end end
    lines[1] = "You're in a party" .. (#names > 0 and (" with " .. table.concat(names, ", ")) or "") .. "."
    return lines
  end
  local now = {}
  for i = 1, n do
    local m = list[i]
    now[m.plain] = true
    local p = prev[m.plain]
    if m.slot ~= 0 then
      if not p then
        lines[#lines + 1] = m.plain .. " joined the party."
      elseif p.online ~= m.online and isFriend(m.plain) then
        lines[#lines + 1] = m.plain .. (m.online and " is back online." or " went offline.")
      elseif not quiet and m.online and p.online and p.inScene ~= m.inScene then
        if m.inScene then
          lines[#lines + 1] = m.plain .. " is here."
        else
          lines[#lines + 1] = m.plain .. " left this scene" .. (m.scene and (" for " .. m.scene) or "") .. "."
        end
      end
    end
  end
  local gone = {}
  for name in pairs(prev) do
    if not now[name] then gone[#gone + 1] = name end
  end
  table.sort(gone)
  for _, name in ipairs(gone) do lines[#lines + 1] = name .. " left the party." end
  return lines
end

-- Whether a name is on your friends list or in your guild (read now: only for an online change).
local function friendOrGuild(plain)
  local lower = plain:lower()
  for _, fn in ipairs({ ShroudGetFriends, ShroudGetGuildMembers }) do
    if type(fn) == "function" then
      local ok, list = pcall(fn)
      if ok then
        for _, f in ipairs(T.List(list)) do
          local name = T.Field(f, "name")
          if type(name) == "string" and T.PlainName(name):lower() == lower then return true end
        end
      end
    end
  end
  return false
end

-- Compares the members just read with the last reading and queues what changed.
local function noteChanges()
  if not T.Notify.IsOn("party") then
    known = nil
    return
  end
  local lines = PT.Changes(known, members, memberCount, T.Now() < quietUntil, friendOrGuild)
  local was = known or {}
  known = {}
  for i = 1, memberCount do
    local m = members[i]
    local k = was[m.plain] or {}
    k.online, k.inScene, k.scene = m.online, m.inScene, m.scene
    known[m.plain] = k
  end
  if #lines == 0 then return end
  for _, line in ipairs(lines) do
    partyEvents.n = partyEvents.n + 1
    partyEvents.list[#partyEvents.list + 1] = { id = partyEvents.n, text = line }
    if #partyEvents.list > PT.EVENTS_KEEP then table.remove(partyEvents.list, 1) end
  end
  T.Notify.Check()
end
PT.NoteChanges = noteChanges

-- The notification source's Check (docs.lua): the changes not yet delivered, one line each.
function PT.EventsCheck(seen)
  local last = type(seen) == "number" and seen or 0
  if partyEvents.n <= last then return nil end
  local lines = {}
  for _, e in ipairs(partyEvents.list) do
    if e.id > last then lines[#lines + 1] = e.text end
  end
  if #lines == 0 then return nil end
  return { title = "Party", text = table.concat(lines, " "), seen = partyEvents.n }
end

-- Watch alerts (owner, 2026-10-18): a member in your scene dropping below `alertBelow` % health (the row's health bar
-- flashing while under it; told again once back above it by PT.REARM points), or a debuff named in `alertDebuffs`
-- landing on one (each member's effects read in turn, so within a couple of seconds; one there at the member's first
-- read isn't told). The "Party alerts" notification (docs.lua, key "party_alerts": the notification HUD with a ping by
-- default). The strip does the reading: alerts need it on. `alertBelow` = 0 (off) or PT.ALERT_MIN..PT.ALERT_MAX;
-- `alertDebuffs` = { name parts, <= PT.WATCH_MAX }.
PT.ALERT_MIN, PT.ALERT_MAX = 5, 90
PT.REARM = 10
PT.FLASH_COLOR = "@text-bright"
local partyAlerts = { n = 0, list = {} }

local function queueAlert(text)
  partyAlerts.n = partyAlerts.n + 1
  partyAlerts.list[#partyAlerts.list + 1] = { id = partyAlerts.n, text = text }
  if #partyAlerts.list > PT.EVENTS_KEEP then table.remove(partyAlerts.list, 1) end
end

-- Whether an alert can come: one set, and the strip (which reads the party) on.
function PT.AlertsSet()
  return PT.Has() and pprefs.show == true and ((pprefs.alertBelow or 0) > 0 or #(pprefs.alertDebuffs or {}) > 0)
end

function PT.AlertsCheck(seen)
  local last = type(seen) == "number" and seen or 0
  if partyAlerts.n <= last then return nil end
  local lines = {}
  for _, e in ipairs(partyAlerts.list) do
    if e.id > last then lines[#lines + 1] = e.text end
  end
  if #lines == 0 then return nil end
  return { title = "Party alert", text = table.concat(lines, " "), seen = partyAlerts.n }
end

-- Health below the alert level: a member crossing under it is told once (pure but for the queue and `lowNow`).
-- Returns whether the member is under it now (the row flashes).
function PT.CheckLow(m)
  local below = pprefs.alertBelow or 0
  local share = PT.Share(m)
  if below <= 0 or m.slot == 0 or not share or m.dead then
    lowNow[m.plain] = nil
    return false
  end
  local pct = share * 100
  if pct < below then
    if not lowNow[m.plain] then
      lowNow[m.plain] = true
      queueAlert(m.plain .. " is at " .. math.floor(pct + 0.5) .. "% health.")
      return true, true
    end
    return true
  end
  if pct >= below + PT.REARM then lowNow[m.plain] = nil end
  return false
end

-- The alert debuffs on a member's runes: new ones (not in `had`, the names present at the last read) are told,
-- unless `first`. `had` is updated in place. Returns how many were told.
function PT.CheckDebuffs(plain, runes, had, first)
  local list = pprefs.alertDebuffs
  if not list or #list == 0 then return 0 end
  local told = 0
  for name in pairs(had) do had[name] = false end
  for _, r in ipairs(T.List(runes)) do
    local name = T.Field(r, "RuneName")
    if T.Field(r, "IsDebuff") == true and PT.Watched(name, list) then
      if had[name] == nil and not first then
        queueAlert(plain .. ": " .. name .. ".")
        told = told + 1
      end
      had[name] = true
    end
  end
  for name, here in pairs(had) do
    if not here then had[name] = nil end
  end
  return told
end

-- ShroudOnSceneLoaded (core.lua): the members' scene changes go untold for a moment.
function PT.OnSceneLoaded() quietUntil = T.Now() + PT.SCENE_QUIET end

-- ShroudOnPartyChanged (core.lua): someone joined, left, moved, went elsewhere or (API 45) died.
-- Every kind of change told comes with this call, so the comparison is made only here.
function PT.OnPartyChanged()
  if not PT.Has() then return end
  if pprefs.show then PT.Poll() else readMembers() end   -- read anyway: combat.lua's names and deaths
  if T.Notify.IsOn("party") then noteChanges() end
end

-- Settings ------------------------------------------------------------------

function PT.SetShow(on)
  pprefs.show = on == true
  pSave()
  PT.Poll()
  T.Config.Sync()
end

function PT.GetCombatOnly() return pprefs.combatOnly == true end
function PT.SetCombatOnly(on)
  pprefs.combatOnly = on == true
  pSave()
  PT.Poll()
  T.Hud.Refresh()
  T.Config.Sync()
end

function PT.GetSelf() return pprefs.self == true end
function PT.SetSelf(on)
  pprefs.self = on == true
  pSave()
  PT.Poll()
  T.Config.Sync()
end

function PT.GetSort() return pSort() end
-- "party" or "health". Returns false for anything else.
function PT.SetSort(which)
  if not PT.SORT_LABELS[which] then return false end
  pprefs.sort = which
  pSave()
  PT.Poll()
  T.Config.Sync()
  return true
end

-- A size change: the rows' elements are restyled by a rebuild of the strip (a player's action; at most 16 rows).
local function resize()
  if pContent then T.Hud.Rebuild("party") end
end

function PT.GetWidth() return pWidth() end
function PT.SetWidth(n)
  if type(n) ~= "number" or n ~= math.floor(n) or n < PT.WIDTH_MIN or n > PT.WIDTH_MAX then return false end
  if n == pWidth() then return true end
  pprefs.width = n
  pSave()
  resize()
  T.Config.Sync()
  return true
end

function PT.GetNumbers() return pprefs.numbers ~= false end
function PT.SetNumbers(on)
  pprefs.numbers = on == true
  pSave()
  resize()
  T.Config.Sync()
end

function PT.GetReach() return pprefs.reach or PT.REACH_DEFAULT end
function PT.ReachLabel(m)
  for _, c in ipairs(PT.REACH_CHOICES) do if c[1] == m then return c[2] end end
  return nil
end
-- Members in your scene farther than this are dimmed (0: off). Returns false for a value not in PT.REACH_CHOICES.
function PT.SetReach(m)
  if not PT.ReachLabel(m) then return false end
  pprefs.reach = m
  pSave()
  PT.Poll()
  T.Config.Sync()
  return true
end

-- Effects: debuffs on or off, the watched buffs (name parts), only your own copies of them, how many and how big.
function PT.GetDebuffs() return pprefs.debuffs ~= false end
function PT.SetDebuffs(on)
  local was = effectsOn()
  pprefs.debuffs = on == true
  pSave()
  if was ~= effectsOn() then resize() else PT.Poll() end
  T.Config.Sync()
end

function PT.GetWatch() return pprefs.watch or {} end
-- Adds a watched name part. Returns ok, message (as the settings' name list wants).
function PT.AddWatch(text)
  local part = T.Trim(text or "")
  if part == "" then return false, "Type a buff's name, or part of one." end
  local list = PT.GetWatch()
  for _, p in ipairs(list) do
    if p:lower() == part:lower() then return false, "\"" .. p .. "\" is watched already." end
  end
  if #list >= PT.WATCH_MAX then return false, "At most " .. PT.WATCH_MAX .. " watched buffs." end
  local was = effectsOn()
  local copy = {}
  for i, p in ipairs(list) do copy[i] = p end
  copy[#copy + 1] = part
  pprefs.watch = copy
  pSave()
  if was ~= effectsOn() then resize() end
  T.Config.Sync()
  return true, "Watching \"" .. part .. "\" on your party."
end
function PT.RemoveWatch(text)
  local part = T.Trim(text or ""):lower()
  local copy, gone = {}, nil
  for _, p in ipairs(PT.GetWatch()) do
    if p:lower() == part then gone = p else copy[#copy + 1] = p end
  end
  if not gone then return false, "\"" .. tostring(text) .. "\" isn't watched." end
  local was = effectsOn()
  pprefs.watch = copy
  pSave()
  if was ~= effectsOn() then resize() end
  T.Config.Sync()
  return true, "No longer watching \"" .. gone .. "\"."
end

-- Watch alerts: the health level (0: off) and the debuffs to tell.
function PT.GetAlertBelow() return pprefs.alertBelow or 0 end
function PT.SetAlertBelow(n)
  if type(n) ~= "number" or n ~= math.floor(n) or (n ~= 0 and (n < PT.ALERT_MIN or n > PT.ALERT_MAX)) then
    return false
  end
  pprefs.alertBelow = n
  pSave()
  lowNow = {}
  T.Config.Sync()
  return true
end

function PT.GetAlertDebuffs() return pprefs.alertDebuffs or {} end
function PT.AddAlertDebuff(text)
  local part = T.Trim(text or "")
  if part == "" then return false, "Type a debuff's name, or part of one." end
  local list = PT.GetAlertDebuffs()
  for _, p in ipairs(list) do
    if p:lower() == part:lower() then return false, "\"" .. p .. "\" is on the list already." end
  end
  if #list >= PT.WATCH_MAX then return false, "At most " .. PT.WATCH_MAX .. " debuffs." end
  local copy = {}
  for i, p in ipairs(list) do copy[i] = p end
  copy[#copy + 1] = part
  pprefs.alertDebuffs = copy
  pSave()
  T.Config.Sync()
  return true, "An alert when \"" .. part .. "\" lands on a party member."
end
function PT.RemoveAlertDebuff(text)
  local part = T.Trim(text or ""):lower()
  local copy, gone = {}, nil
  for _, p in ipairs(PT.GetAlertDebuffs()) do
    if p:lower() == part then gone = p else copy[#copy + 1] = p end
  end
  if not gone then return false, "\"" .. tostring(text) .. "\" isn't on the list." end
  pprefs.alertDebuffs = copy
  pSave()
  T.Config.Sync()
  return true, "No alert for \"" .. gone .. "\" any more."
end

function PT.GetAggro() return pprefs.aggro ~= false end
function PT.SetAggro(on)
  pprefs.aggro = on == true
  pSave()
  PT.Poll()
  T.Config.Sync()
end

function PT.GetMine() return pprefs.mine == true end
function PT.SetMine(on)
  pprefs.mine = on == true
  pSave()
  effBy = {}
  PT.Poll()
  T.Config.Sync()
end

function PT.GetIcons() return pIcons() end
function PT.SetIcons(n)
  if type(n) ~= "number" or n ~= math.floor(n) or n < 0 or n > PT.ICONS_MAX then return false end
  pprefs.icons = n
  pSave()
  effBy = {}
  resize()
  T.Config.Sync()
  return true
end

function PT.GetIconSize() return pIconSize() end
function PT.SetIconSize(n)
  if type(n) ~= "number" or n ~= math.floor(n) or n < PT.ICON_MIN or n > PT.ICON_MAX then return false end
  if n == pIconSize() then return true end
  pprefs.iconSize = n
  pSave()
  resize()
  T.Config.Sync()
  return true
end

function PT.GetShade() return T.ShadeOf(pprefs.shade) end
function PT.SetShade(n)
  pprefs.shade = T.ShadeOf(n)
  pSave()
  if pContent then pContent:SetStyle{ backgroundColor = T.ShadeColor(pprefs.shade) } end
  T.Config.Sync()
end

-- The General text size changed (T.Window.ApplyText).
function PT.ApplyText() resize() end

function PT.GetSavedPosition() return pprefs.x, pprefs.y end
function PT.SavePosition(x, y)
  if x ~= pprefs.x or y ~= pprefs.y then
    pprefs.x, pprefs.y = x, y
    pSave()
  end
end

local partyMover = T.Hud.MoverFor("party", PT.HOME)
PT.GetPosition, PT.MoveTo, PT.Nudge, PT.ResetPosition = partyMover.Get, partyMover.MoveTo, partyMover.Nudge,
  partyMover.Reset
PT.NUDGE = 10

function PT.Init()
  local saved = T.ReadSaved("party")
  pprefs = { show = false }
  if type(saved) == "table" then
    pprefs.show = saved.show == true
    pprefs.combatOnly = saved.combatOnly == true
    pprefs.self = saved.self == true
    if PT.SORT_LABELS[saved.sort] then pprefs.sort = saved.sort end
    local w = saved.width
    if type(w) == "number" and w >= PT.WIDTH_MIN and w <= PT.WIDTH_MAX then pprefs.width = math.floor(w) end
    pprefs.numbers = saved.numbers ~= false
    for _, c in ipairs(PT.REACH_CHOICES) do if saved.reach == c[1] then pprefs.reach = c[1] end end
    pprefs.debuffs = saved.debuffs ~= false
    local below = saved.alertBelow
    if type(below) == "number" and below >= PT.ALERT_MIN and below <= PT.ALERT_MAX then
      pprefs.alertBelow = math.floor(below)
    end
    for _, key in ipairs({ "watch", "alertDebuffs" }) do
      if type(saved[key]) == "table" then
        local list = {}
        for _, p in ipairs(saved[key]) do
          if type(p) == "string" and p ~= "" and #list < PT.WATCH_MAX then list[#list + 1] = p end
        end
        pprefs[key] = list
      end
    end
    pprefs.mine = saved.mine == true
    pprefs.aggro = saved.aggro ~= false
    local ic = saved.icons
    if type(ic) == "number" and ic >= 0 and ic <= PT.ICONS_MAX then pprefs.icons = math.floor(ic) end
    local sz = saved.iconSize
    if type(sz) == "number" and sz >= PT.ICON_MIN and sz <= PT.ICON_MAX then pprefs.iconSize = math.floor(sz) end
    if type(saved.shade) == "number" then pprefs.shade = T.ShadeOf(saved.shade) end
    if type(saved.x) == "number" and type(saved.y) == "number" then pprefs.x, pprefs.y = saved.x, saved.y end
  end
  members, order, memberCount, shownCount = {}, {}, 0, 0
  effBy, effCursor, lowNow = {}, 0, {}
  known, quietUntil = nil, -math.huge
  -- Notices waiting belonged to the character before (a switch runs this again; the sources' `seen` starts afresh):
  -- drop them, keeping the running numbers, so a `seen` already past them still holds nothing back.
  partyEvents.list, partyAlerts.list = {}, {}
  nameSet, selfKey, wasDead = {}, nil, {}
  if PT.Has() then
    readMembers()
    if T.Notify.IsOn("party") then noteChanges() end    -- the baseline: nothing told for who's there at a start
  end
  wasWanted, wasShown = false, false
  T.Hud.Register("party", PT)
  if pprefs.show then
    shownCount = PT.Order(members, memberCount, pprefs.self == true, pSort(), order)
    wasWanted = PT.Wanted()
    wasShown = PT.IsShown()
  end
  T.RegisterPeriodic(PPERIODIC, PT.Poll, PT.POLL, true)
end

-- How many names the per-member state keeps (effects, alert state, deaths): for the debug line and the tests.
function PT.CacheNames()
  local n = 0
  for _, by in ipairs({ effBy, lowNow, wasDead }) do
    for _ in pairs(by) do n = n + 1 end
  end
  return n
end

-- /toolbox party debug: what the game reports.
function PT.DebugLines()
  local lines = {}
  local okC, count = pcall(ShroudGetPartyMemberCount)
  lines[1] = string.format("Party: %s members (ShroudGetPartyMemberCount), read %s%s; setting %s; %s; %d kept",
    okC and tostring(count) or "?", tostring(PT.ReadParty(members)),
    PT.Has() and "" or (" (" .. PT.NEEDS .. ")"), pprefs.show and "on" or "off", T.Hud.Debug("party"),
    PT.CacheNames())
  for i = 1, math.min(memberCount, PT.MAX) do
    local m = members[i]
    lines[#lines + 1] = string.format("  slot %s %s: %s, online %s, scene %s, health %s / %s, focus %s / %s, near"
      .. " %s%s%s", tostring(m.slot), tostring(m.name), m.inScene and "here" or "elsewhere", tostring(m.online),
      tostring(m.scene), tostring(m.hp), tostring(m.maxHp), tostring(m.focus), tostring(m.maxFocus), tostring(m.near),
      m.dead and ", dead" or "", m.leader and ", leader" or "")
  end
  return lines
end

-- the strip: built after the others, before the target (which goes last)
table.insert(T.Hud.ORDER, #T.Hud.ORDER, "party")
T.Hud.NAMES.party = "party"
-- its settings are cleared by Backup & reset
T.Backup.KEYS[#T.Backup.KEYS + 1] = "party"

-- The settings page (config.lua builds it with its helpers `h`, after Health bars): the controls' ids in CONFIG_IDS.
PT.CONFIG_IDS = { "pt_show", "pt_combat", "pt_self", "pt_sort", "pt_width", "pt_width_value", "pt_numbers",
                  "pt_reach", "pt_shade", "pt_shade_value", "pt_debuffs", "pt_watch", "pt_watch_field",
                  "pt_watch_msg", "pt_watch_add", "pt_watch_remove", "pt_mine", "pt_icons", "pt_icons_value",
                  "pt_icon_size", "pt_icon_size_value", "pt_alert_below", "pt_alert_below_value", "pt_alert_debuffs",
                  "pt_alert_debuffs_field", "pt_alert_debuffs_msg", "pt_alert_debuffs_add",
                  "pt_alert_debuffs_remove", "pt_aggro" }

function PT.ConfigSection(h)
  local ui = h.UI
  local sorts, reaches = {}, {}
  for i, key in ipairs(PT.SORTS) do sorts[i] = PT.SORT_LABELS[key] end
  for i, c in ipairs(PT.REACH_CHOICES) do reaches[i] = c[2] end
  return ui.Column{ children = {
    h.heading("Party Toolbelt", true),
    ui.Label{ text = "Your party on a strip of its own, apart from your Toolbelt: a row per member with their health"
      .. " and focus. The lowest health's name is red; a member out of your scene is dimmed. It shows while you're"
      .. " in a party (and while this window is open, to place it).", class = "dim",
      style = { whiteSpace = "wrap" } },
    ui.Toggle{ id = "pt_show", text = "Show the Party Toolbelt", value = PT.GetShow(), enabled = PT.Has(),
      tooltip = PT.Has() and "Shows while you're in a party" or PT.NEEDS,
      onChange = function(_, v) PT.SetShow(v) end },
    ui.Toggle{ id = "pt_combat", text = "Only during combat", value = PT.GetCombatOnly(),
      tooltip = "Hidden out of combat (and shown a little after it, as the Toolbelt)",
      onChange = function(_, v) PT.SetCombatOnly(v) end },
    ui.Toggle{ id = "pt_self", text = "Include yourself", value = PT.GetSelf(),
      tooltip = "Your own row too (your Toolbelt has your bars already)",
      onChange = function(_, v) PT.SetSelf(v) end },
    h.dropdownRow("Order", { id = "pt_sort", choices = sorts, value = PT.SORT_LABELS[PT.GetSort()],
      tooltip = "Party order (as the game's party frame), or the lowest health first (for healing)",
      onChange = function(_, label)
        for key, l in pairs(PT.SORT_LABELS) do if l == label then PT.SetSort(key) end end
      end }),
    ui.Toggle{ id = "pt_numbers", text = "Show the health percent", value = PT.GetNumbers(),
      tooltip = "\"73%\" after the bars (or dead, away, offline); hover a row for the numbers",
      onChange = function(_, v) PT.SetNumbers(v) end },
    ui.Toggle{ id = "pt_aggro", text = "Mark who your target is attacking", value = PT.GetAggro(),
      tooltip = T.Aggro.Has() and ("Their name led by \"" .. PT.AGGRO_MARK:gsub(" $", "") .. "\", from your"
        .. " target's aggro list") or T.Aggro.NEEDS,
      onChange = function(_, v) PT.SetAggro(v) end },
    h.dropdownRow("Dim members farther than", { id = "pt_reach", choices = reaches,
      value = PT.ReachLabel(PT.GetReach()),
      tooltip = "Members in your scene out of this reach (a heal's, say) are dimmed a little; those elsewhere more."
        .. " Off: only those elsewhere",
      onChange = function(_, label)
        for _, c in ipairs(PT.REACH_CHOICES) do if c[2] == label then PT.SetReach(c[1]) end end
      end }),
    h.slider("pt_width", "Bar length", PT.WIDTH_MIN, PT.WIDTH_MAX, 10, PT.GetWidth(), "The bars' length in pixels",
      function(n) PT.SetWidth(n) end),
    h.shadeSlider("pt_shade", PT.GetShade(), "the party rows", function(n) PT.SetShade(n) end),
    h.heading("Effects on the party"),
    ui.Label{ text = "After each member's bars: their debuffs, then the buffs you watch, with the time left as a"
      .. " sweep; debuffs outlined red, the soonest to end first.", class = "dim", style = { whiteSpace = "wrap" } },
    ui.Toggle{ id = "pt_debuffs", text = "Show every debuff", value = PT.GetDebuffs(),
      onChange = function(_, v) PT.SetDebuffs(v) end },
    ui.Label{ text = "Watched buffs (a heal over time you keep up, say):", class = "text",
      style = { marginTop = 4 } },
    h.nameList("pt_watch", "Buffs whose names contain these show on your party's rows", PT.AddWatch,
      PT.RemoveWatch),
    ui.Toggle{ id = "pt_mine", text = "Only the watched buffs you cast", value = PT.GetMine(),
      tooltip = "A watched buff shows only when it's yours (another healer's copy doesn't count), with your copy's"
        .. " time left",
      onChange = function(_, v) PT.SetMine(v) end },
    h.slider("pt_icons", "Most effects a member", 0, PT.ICONS_MAX, 1, PT.GetIcons(), "0: no effects",
      function(n) PT.SetIcons(n) end),
    h.slider("pt_icon_size", "Effect icon size", PT.ICON_MIN, PT.ICON_MAX, 2, PT.GetIconSize(),
      "The effect icons' size in pixels", function(n) PT.SetIconSize(n) end),
    h.heading("Alerts"),
    ui.Label{ text = "A Party alert (Settings, Notifications: the notification HUD with a ping by default) when a"
      .. " member drops below a health level, their health bar flashing meanwhile, or a debuff you name lands on"
      .. " one. They need the Party Toolbelt on.", class = "dim", style = { whiteSpace = "wrap" } },
    h.slider("pt_alert_below", "Alert below this health (%)", 0, PT.ALERT_MAX, 5, PT.GetAlertBelow(),
      "Once each time a member goes under it (" .. PT.ALERT_MIN .. "-" .. PT.ALERT_MAX .. "); 0: off",
      function(n)
        if n > 0 and n < PT.ALERT_MIN then n = PT.ALERT_MIN end
        PT.SetAlertBelow(n)
      end),
    ui.Label{ text = "Alert when these debuffs land:", class = "text", style = { marginTop = 4 } },
    h.nameList("pt_alert_debuffs", "Debuffs whose names contain these give an alert as they land on a member",
      PT.AddAlertDebuff, PT.RemoveAlertDebuff),
    h.positionRows("party", PT, "Position"),
    ui.Label{ text = "The names follow the General text size. Move the strip here, by its grip or with /toolbox party"
      .. " move.", class = "dim", style = { whiteSpace = "wrap", marginTop = 6 } },
  } }
end

function PT.ConfigSync(h)
  h.setValue("pt_show", PT.GetShow())
  h.setValue("pt_combat", PT.GetCombatOnly())
  h.setValue("pt_self", PT.GetSelf())
  h.setValue("pt_sort", PT.SORT_LABELS[PT.GetSort()])
  h.setValue("pt_numbers", PT.GetNumbers())
  h.setValue("pt_reach", PT.ReachLabel(PT.GetReach()))
  h.setValue("pt_debuffs", PT.GetDebuffs())
  h.setValue("pt_mine", PT.GetMine())
  h.setValue("pt_aggro", PT.GetAggro())
  h.setEnabled("pt_aggro", PT.GetShow() and PT.Has() and T.Aggro.Has())
  h.sliderValue("pt_icons", PT.GetIcons())
  h.sliderValue("pt_icon_size", PT.GetIconSize())
  h.sliderValue("pt_alert_below", PT.GetAlertBelow())
  local alerts = PT.GetAlertDebuffs()
  h.setText("pt_alert_debuffs", #alerts > 0 and ("Alerts for: " .. table.concat(alerts, ", ")) or "Alerts for: none")
  local watch = PT.GetWatch()
  h.setText("pt_watch", #watch > 0 and ("Watched: " .. table.concat(watch, ", ")) or "Watched: none")
  h.setEnabled("pt_show", PT.Has())
  h.sliderValue("pt_width", PT.GetWidth())
  h.sliderValue("pt_shade", PT.GetShade())
  for _, id in ipairs({ "pt_combat", "pt_self", "pt_sort", "pt_numbers", "pt_reach", "pt_width", "pt_shade",
                        "pt_debuffs", "pt_watch_field", "pt_watch_add", "pt_watch_remove", "pt_mine", "pt_icons",
                        "pt_icon_size", "pt_alert_below", "pt_alert_debuffs_field", "pt_alert_debuffs_add",
                        "pt_alert_debuffs_remove" }) do
    h.setEnabled(id, PT.GetShow() and PT.Has())
  end
end

-- ===========================================================================
-- Toolbox.Aggro: your target's aggro list (/toolbox aggro)
-- ===========================================================================
-- Owner, 2026-11-01 (1.11.0): API 54's ShroudGetTargetAggro, the list /verbose aggro shows over a creature: who it is
-- attacking and up to six it holds threat against, highest first, each with its share of the top one. A Toolbelt part
-- like the others (Settings, Toolbelt: Off / Own strip / In Toolbelt):
-- - In Toolbelt: one line as the buff column's last row (AG.BuildRow, built by the buff bar; last so its coming and
--   going moves nothing above it): "On you; next phil 82%" or "On phil; you 2nd, 64%", with a bar: on you, the next
--   one's share (how close they are to taking it), else yours (how close you are to pulling it); the whole list in its
--   tooltip.
-- - Own strip: the aggro meter, the creature's name and a row a name (share bar and percent; who it's attacking in
--   AG.ON_COLOR, you in AG.YOU_COLOR, one it can't reach dimmed).
-- Shown only when the list says something: there is one and it isn't just you (solo, it would always read 100%).
-- Read every AG.POLL s and on a target change while switched on; the game asks for a copy at most once a second, and
-- for most creatures the first read answers nil (another client runs them).
-- Alerts (the "Aggro alerts" notification, docs.lua: the notification HUD with a ping by default): the creature turning
-- to you (`pulled`, default on) or away from you (`lost`, default off), for the same target, at most once an
-- AG.ALERT_GAP s each.
-- Only from Lua API 54 (AG.API), feature-detected; the settings greyed out below it.
-- Saved var "aggro": { show = bool (default false), glue = bool (default true), pulled = bool (default true),
-- lost = bool (default false), shade = 0..90, x, y }.

local AG = {}
Toolbox.Aggro = AG

AG.API = 54
AG.FRAME_ID = "toolbox_aggro"
AG.HOME = { 40, 640 }
AG.POLL = 0.5
AG.READ_EVERY = 0.9            -- the game's copy changes once a second (review 81): one read serves the polls between
AG.MAX = 6                     -- the game lists six at most
AG.ROW_CELLS = 7               -- the Toolbelt line's width in icon cells
AG.BAR_CELLS = 2               -- ... of which its bar
AG.NAME_CHARS = 13             -- the meter's name column, in characters of the text size
AG.BAR_W = 90                  -- the meter's bars
AG.ALERT_GAP = 3
AG.UNREACHABLE = 0.5           -- the opacity of a row the creature can't get to
AG.NAME_COLOR, AG.YOU_COLOR, AG.ON_COLOR = "@text", "@text-bright", "@red"
AG.BAR_COLOR, AG.YOURS_COLOR = "@gold", "@red"   -- the bar: a rival's share, yours
AG.HINT = "Aggro"              -- shown while settings are open and there's no list
AG.NEEDS = "Needs a newer game client (Lua API " .. AG.API .. ")"
local APERIODIC = "toolbox_aggro"

local aprefs = { show = false }
local aRead = { n = 0, entries = {} }   -- the last list (AG.Read's shape), reused
local aHas = false             -- whether it says something now (AG.Worth)
local aFor = nil               -- the target id the alerts' state belongs to
local aOnYou = nil             -- ... whether it was on you at the last read (nil: not known yet)
local aAlertAt = {}            -- kind -> T.Now() of its last alert
local aAlerts = { n = 0, list = {} }
local aRow, aLine, aBar = nil, nil, nil      -- the Toolbelt line
local aContent, aHead = nil, nil             -- the meter strip
local aRows = {}               -- i -> { row, name, bar, pct, last = {} }
local aLast = {}               -- the Toolbelt line's last values
local aRowShown = nil          -- the Toolbelt line's visibility as last set
local aWasShown = false        -- the meter's IsShown at the last poll

local function aSave() T.Save("aggro", aprefs) end

function AG.Has()
  return type(ShroudGetTargetAggro) == "function" and type(ShroudLuaApiVersion) == "number"
    and ShroudLuaApiVersion >= AG.API
end

local function lowerPlain(s)
  if type(s) ~= "string" or s == "" then return nil end
  return T.PlainName(s):lower()
end

-- Reads the game's answer into `out` (reused: { target, targetYou, n, entries = { { name, value, share, unreachable,
-- you } } }); `me` is your plain name in lower case (an entry or the target named so is you). Returns whether there
-- was a list. Pure.
function AG.Read(raw, out, me)
  out.n, out.target, out.targetYou = 0, nil, false
  if raw == nil then return false end
  local target = T.Field(raw, "target")
  if type(target) == "string" and target ~= "" then
    out.target = T.PlainName(target)
    out.targetYou = me ~= nil and lowerPlain(target) == me
  end
  for _, e in ipairs(T.List(T.Field(raw, "entries"))) do
    if out.n >= AG.MAX then break end
    local name = T.Field(e, "name")
    if type(name) == "string" and name ~= "" then
      out.n = out.n + 1
      local slot = out.entries[out.n]
      if not slot then
        slot = {}
        out.entries[out.n] = slot
      end
      slot.name = T.PlainName(name)
      local v, share = T.Field(e, "value"), T.Field(e, "share")
      slot.value = (type(v) == "number" and v == v) and v or 0
      slot.share = (type(share) == "number" and share == share) and math.max(0, math.min(1, share)) or 0
      slot.unreachable = T.Field(e, "unreachable") == true
      slot.you = T.Field(e, "you") == true or (me ~= nil and lowerPlain(name) == me)
    end
  end
  return true
end

-- Whether the list says anything: someone besides you on it. Pure.
function AG.Worth(a)
  if a.n == 0 then return false end
  return not (a.n == 1 and a.entries[1].you)
end

-- Your place on the list (nil off it) and your share. Pure.
function AG.Rank(a)
  for i = 1, a.n do
    if a.entries[i].you then return i, a.entries[i].share end
  end
  return nil, 0
end

-- Who it's on: the name and whether that is you; the top of the list when the game doesn't say. Pure.
function AG.Holder(a)
  if a.target then return a.target, a.targetYou end
  local top = a.entries[1]
  if top then return top.name, top.you end
  return nil, nil
end

function AG.Ordinal(n)
  local last2 = n % 100
  if last2 >= 11 and last2 <= 13 then return n .. "th" end
  local last = n % 10
  if last == 1 then return n .. "st" elseif last == 2 then return n .. "nd" elseif last == 3 then return n .. "rd" end
  return n .. "th"
end

local function pct(share) return math.floor(share * 100 + 0.5) .. "%" end

-- The first one on the list who isn't you (a rival), or nil. Pure.
local function rival(a)
  for i = 1, a.n do
    if not a.entries[i].you then return a.entries[i] end
  end
  return nil
end

-- The Toolbelt line: its text, the bar's fill and color. Pure.
function AG.Line(a)
  local holder, onYou = AG.Holder(a)
  local rank, share = AG.Rank(a)
  if onYou then
    local other = rival(a)
    if other then return "On you; next " .. other.name .. " " .. pct(other.share), other.share, AG.BAR_COLOR end
    return "On you", 0, AG.BAR_COLOR
  end
  local you = "you're not on it"
  if rank then you = "you " .. AG.Ordinal(rank) .. ", " .. pct(share) end
  if holder then return "On " .. holder .. "; " .. you, share, AG.YOURS_COLOR end
  return "Aggro: " .. you, share, AG.YOURS_COLOR
end

-- The whole list, a line each (the Toolbelt line's tooltip). Pure.
function AG.Tooltip(a, creature)
  local lines = { "Aggro" .. (creature and (": " .. creature) or "") }
  local holder = AG.Holder(a)
  if holder then lines[2] = "Attacking " .. holder end
  for i = 1, a.n do
    local e = a.entries[i]
    lines[#lines + 1] = i .. ". " .. e.name .. (e.you and " (you)" or "") .. " " .. pct(e.share)
      .. (e.unreachable and ", can't reach" or "")
  end
  return table.concat(lines, "\n")
end

-- What a change of who it's on says: "pulled" (now on you), "lost" (no longer), or nil. Pure.
function AG.Change(was, now)
  if was == nil or now == nil or was == now then return nil end
  return now and "pulled" or "lost"
end

function AG.GetShow() return aprefs.show == true end
function AG.GetGlue() return aprefs.glue ~= false end
-- In the Toolbelt right now (the setting, and the buff bar switched on).
function AG.Glued() return aprefs.show == true and aprefs.glue ~= false and T.BuffBar.IsEnabled() end

-- For Toolbox.Hud: the meter is its own strip while on and not in the Toolbelt.
function AG.Wanted() return aprefs.show == true and AG.Has() and not AG.Glued() end
function AG.IsShown() return AG.Wanted() and (aHas or T.Config.IsShown()) end

-- The Toolbelt line shows (a list worth showing, or settings open to place it).
local function lineWanted() return AG.Has() and (aHas or T.Config.IsShown()) end

-- Cells the Toolbelt line takes (0 when hidden or not there).
function AG.GluedCount()
  if not AG.Glued() or not lineWanted() then return 0 end
  return AG.ROW_CELLS
end

-- ---------------------------------------------------------------------------
-- The Toolbelt line
-- ---------------------------------------------------------------------------

local function lineMetrics()
  local s, gap = T.BuffBar.GetSize(), T.BuffBar.GAP
  local cell = s + gap
  local barW = AG.BAR_CELLS * cell - gap
  return { s = s, gap = gap, w = AG.ROW_CELLS * cell - gap, barW = barW, barH = math.max(4, math.floor(s * 0.35)),
           textW = (AG.ROW_CELLS - AG.BAR_CELLS) * cell - gap,
           font = math.max(9, math.min(T.Window.GetFont(), math.floor(s * 0.55))) }
end

-- The buff bar's last row (BB.BuildContent).
function AG.BuildRow()
  local m = lineMetrics()
  aLast, aRowShown = {}, nil
  aRow = UI.Row{ id = "aggro", visible = false, style = { width = m.w, height = m.s, minHeight = m.s,
    maxHeight = m.s, marginTop = m.gap, alignItems = "center" }, children = {
      UI.Bar{ id = "aggro_bar", value = 0, color = AG.BAR_COLOR, tooltip = AG.HINT,
        style = { width = m.barW, height = m.barH } },
      UI.Label{ id = "aggro_line", text = AG.HINT, class = "text", tooltip = AG.HINT,
        style = T.Window.TextStyle({ width = m.textW, marginLeft = m.gap, marginRight = 0, whiteSpace = "nowrap" },
          m.font, 1) },
    } }
  aBar, aLine = aRow:Find("aggro_bar"), aRow:Find("aggro_line")
  return aRow
end

-- A size changed (the buff bar's icon size, the General text size): in place.
function AG.ApplySize()
  if not aRow then return end
  local m = lineMetrics()
  aRow:SetStyle{ width = m.w, height = m.s, minHeight = m.s, maxHeight = m.s, marginTop = m.gap }
  aBar:SetStyle{ width = m.barW, height = m.barH }
  aLine:SetStyle(T.Window.TextStyle({ width = m.textW, marginLeft = m.gap, marginRight = 0, whiteSpace = "nowrap" },
    m.font, 1))
end

local function setLast(store, element, key, value, method)
  if store[key] == value then return end
  store[key] = value
  element[method](element, value)
end

local function creatureName()
  if not ShroudHasTarget() then return nil end
  return T.Target.Name(ShroudGetTargetName())
end

local function fillLine()
  if not aRow then return end
  local want = lineWanted()
  if want ~= aRowShown then
    aRowShown = want
    aRow:SetVisible(want)
  end
  if not want then return end
  local text, fill, color, tip = AG.HINT, 0, AG.BAR_COLOR, "Your target's aggro list shows here in a fight"
  if aHas then
    text, fill, color = AG.Line(aRead)
    tip = AG.Tooltip(aRead, creatureName())
  end
  setLast(aLast, aLine, "text", text, "SetText")
  setLast(aLast, aBar, "fill", fill, "SetValue")
  setLast(aLast, aBar, "color", color, "SetColor")
  if aLast.tip ~= tip then
    aLast.tip = tip
    aLine:SetTooltip(tip)
    aBar:SetTooltip(tip)
  end
end

-- ---------------------------------------------------------------------------
-- The aggro meter (its own strip)
-- ---------------------------------------------------------------------------

function AG.Metrics()
  local font = T.Window.GetFont()
  local line = math.ceil(font * 1.15) + 1
  local m = { font = font, line = line, gap = math.max(3, math.floor(font / 3)), barW = AG.BAR_W,
              barH = math.max(4, math.floor(line * 0.5 + 0.5)), nameW = math.ceil(font * 0.6 * AG.NAME_CHARS),
              pctW = math.ceil(font * 2.6), rowGap = 2 }
  m.rowW = m.nameW + m.gap + m.barW + m.gap + m.pctW
  return m
end

function AG.BuildContent()
  local m = AG.Metrics()
  local kids = {
    UI.Label{ id = "ag_head", text = AG.HINT, class = "heading", style = T.Window.TextStyle({ width = m.rowW,
      marginLeft = 0, marginRight = 0, whiteSpace = "nowrap" }, m.font, 1) },
  }
  for i = 1, AG.MAX do
    kids[#kids + 1] = UI.Row{ id = "ag_row_" .. i, visible = false, style = { alignItems = "center",
      height = m.line, minHeight = m.line, maxHeight = m.line, marginTop = m.rowGap }, children = {
        UI.Label{ id = "ag_name_" .. i, text = "", class = "text", style = T.Window.TextStyle({ width = m.nameW,
          marginLeft = 0, marginRight = 0, whiteSpace = "nowrap", color = AG.NAME_COLOR }, m.font, 1) },
        UI.Bar{ id = "ag_bar_" .. i, value = 0, color = AG.BAR_COLOR, style = { width = m.barW, height = m.barH,
          marginLeft = m.gap } },
        UI.Label{ id = "ag_pct_" .. i, text = "", class = "text", style = T.Window.TextStyle({ width = m.pctW,
          marginLeft = m.gap, marginRight = 0, whiteSpace = "nowrap", textAlign = "right" }, m.font, 1) },
      } }
  end
  aContent = UI.Column{ id = "aggro_meter", style = { backgroundColor = T.ShadeColor(T.ShadeOf(aprefs.shade)),
    borderRadius = 3, padding = 3 }, children = kids }
  aHead = aContent:Find("ag_head")
  aRows = {}
  for i = 1, AG.MAX do
    aRows[i] = { row = aContent:Find("ag_row_" .. i), name = aContent:Find("ag_name_" .. i),
                 bar = aContent:Find("ag_bar_" .. i), pct = aContent:Find("ag_pct_" .. i), last = {} }
  end
  aLast.head = nil
  AG.Fill()
  return aContent
end

function AG.Unbuilt()
  aContent, aHead, aRows = nil, nil, {}
end

-- The Toolbelt line went with the buff bar's strip (BB.Unbuilt).
function AG.LineUnbuilt()
  aRow, aLine, aBar, aRowShown, AG.inBuffBar = nil, nil, nil, nil, false
  aLast = {}
end

local function meterRows() return aHas and aRead.n or 0 end

function AG.ContentSize()
  local m = AG.Metrics()
  local n = meterRows()
  return m.rowW + 6, m.line + n * (m.line + m.rowGap) + 6
end

function AG.Fill()
  fillLine()
  if not aContent then return end
  local head = AG.HINT
  if aHas then
    local holder = AG.Holder(aRead)
    local creature = creatureName()
    head = (creature or AG.HINT) .. (holder and (": on " .. holder) or "")
  end
  if aLast.head ~= head then
    aLast.head = head
    aHead:SetText(head)
  end
  local holder, onYou = AG.Holder(aRead)
  local holderKey = holder and holder:lower()
  for i = 1, AG.MAX do
    local r = aRows[i]
    local e = aHas and i <= aRead.n and aRead.entries[i] or nil
    local last = r.last
    if (e ~= nil) ~= last.shown then
      last.shown = e ~= nil
      r.row:SetVisible(e ~= nil)
    end
    if e then
      local color = AG.NAME_COLOR
      if (e.you and onYou) or (not e.you and holderKey == e.name:lower() and not onYou) then
        color = AG.ON_COLOR
      elseif e.you then
        color = AG.YOU_COLOR
      end
      setLast(last, r.name, "name", e.you and (e.name .. " (you)") or e.name, "SetText")
      if last.color ~= color then
        last.color = color
        r.name:SetStyle{ color = color }
      end
      setLast(last, r.bar, "share", e.share, "SetValue")
      setLast(last, r.bar, "barColor", e.you and AG.YOURS_COLOR or AG.BAR_COLOR, "SetColor")
      setLast(last, r.pct, "pct", pct(e.share), "SetText")
      local opacity = e.unreachable and AG.UNREACHABLE or 1
      if last.opacity ~= opacity then
        last.opacity = opacity
        r.row:SetStyle{ opacity = opacity }
      end
      local tip = e.unreachable and (e.name .. ": it can't reach them") or ""
      if last.tip ~= tip then
        last.tip = tip
        r.name:SetTooltip(tip)
      end
    end
  end
end

-- ---------------------------------------------------------------------------
-- Reading and alerts
-- ---------------------------------------------------------------------------

local function queueAggro(text)
  aAlerts.n = aAlerts.n + 1
  aAlerts.list[#aAlerts.list + 1] = { id = aAlerts.n, text = text }
  if #aAlerts.list > PT.EVENTS_KEEP then table.remove(aAlerts.list, 1) end
end

-- Whether an alert can come: one switched on, and the aggro part (which reads the list) on.
function AG.AlertsSet()
  return AG.Has() and aprefs.show == true and (aprefs.pulled ~= false or aprefs.lost == true)
end

function AG.AlertsCheck(seen)
  local last = type(seen) == "number" and seen or 0
  if aAlerts.n <= last then return nil end
  local lines = {}
  for _, e in ipairs(aAlerts.list) do
    if e.id > last then lines[#lines + 1] = e.text end
  end
  if #lines == 0 then return nil end
  return { title = "Aggro", text = table.concat(lines, " "), seen = aAlerts.n }
end

-- Tells a change of who the target is on (pure but for the queue and the gap). Returns whether one was told.
function AG.Alert(kind, creature, holder, now)
  if kind == "pulled" and aprefs.pulled == false then return false end
  if kind == "lost" and aprefs.lost ~= true then return false end
  if now < (aAlertAt[kind] or -math.huge) + AG.ALERT_GAP then return false end
  aAlertAt[kind] = now
  local who = creature or "Your target"
  if kind == "pulled" then
    queueAggro("You pulled aggro: " .. who .. " is on you.")
  else
    queueAggro("Aggro lost: " .. who .. " is on " .. (holder or "someone else") .. ".")
  end
  return true
end

-- Reads the target's list into aRead, at most once an AG.READ_EVERY s, at once after a target change (the aggro part's
-- poll and the Party Toolbelt's marker share it). Returns whether there is one.
local aGot, aReadAt = false, -math.huge
local function fetch()
  local now = T.Now()
  if now - aReadAt < AG.READ_EVERY then return aGot end
  aReadAt, aGot = now, false
  if not AG.Has() or not ShroudHasTarget() then
    aFor, aOnYou = nil, nil
    return false
  end
  local id = ShroudGetTargetId()
  if id ~= aFor then aFor, aOnYou = id, nil end
  local ok, raw = pcall(ShroudGetTargetAggro)
  aGot = ok and AG.Read(raw, aRead, lowerPlain(T.PlayerName()))
  return aGot
end

-- The lower plain name of whom your target is attacking (the Party Toolbelt marks their row), or nil.
function AG.AttackingNow()
  if not fetch() then return nil end
  local holder = AG.Holder(aRead)
  return holder and holder:lower() or nil
end

local function readList()
  local had = aHas
  aHas = false
  if fetch() then
    aHas = AG.Worth(aRead)
    local holder, onYou = AG.Holder(aRead)
    local kind = AG.Change(aOnYou, onYou)
    if onYou ~= nil then aOnYou = onYou end
    if kind and AG.Alert(kind, creatureName(), holder, T.Now()) then T.Notify.Check() end
  end
  return had ~= aHas
end

-- From the periodic and a target change.
function AG.Poll()
  if not (aprefs.show and AG.Has()) then
    if aHas then
      aHas = false
      fillLine()
    end
    return
  end
  local changed = readList()
  AG.Fill()
  if changed and AG.Glued() then T.BuffBar.Tick() end     -- the Toolbelt refits to the line coming or going
  local isShown = AG.IsShown()
  if isShown ~= aWasShown or (changed and aContent) then
    aWasShown = isShown
    T.Hud.Refresh()
  end
end

function AG.OnTargetChanged()
  aReadAt = -math.huge                   -- the next read is the new target's, whoever asks (the party marker too)
  if aprefs.show then AG.Poll() end
end

-- ---------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------

function AG.SetShow(on)
  aprefs.show = on == true
  aSave()
  aHas = false
  T.Hud.Build()
  AG.Poll()
  T.BuffBar.Tick()
  T.Config.Sync()
end

-- In the Toolbelt (its last row), or its own strip.
function AG.SetGlue(on)
  aprefs.glue = on == true
  aSave()
  T.Hud.Build()
  AG.Poll()
  T.BuffBar.Tick()
  T.Config.Sync()
end

function AG.GetPulled() return aprefs.pulled ~= false end
function AG.SetPulled(on)
  aprefs.pulled = on == true
  aSave()
  T.Config.Sync()
end

function AG.GetLost() return aprefs.lost == true end
function AG.SetLost(on)
  aprefs.lost = on == true
  aSave()
  T.Config.Sync()
end

function AG.GetShade() return T.ShadeOf(aprefs.shade) end
function AG.SetShade(n)
  aprefs.shade = T.ShadeOf(n)
  aSave()
  if aContent then aContent:SetStyle{ backgroundColor = T.ShadeColor(aprefs.shade) } end
  T.Config.Sync()
end

-- The General text size changed (T.Window.ApplyText).
function AG.ApplyText()
  AG.ApplySize()
  if aContent then T.Hud.Rebuild("aggro") end
end

function AG.GetSavedPosition() return aprefs.x, aprefs.y end
function AG.SavePosition(x, y)
  if x ~= aprefs.x or y ~= aprefs.y then
    aprefs.x, aprefs.y = x, y
    aSave()
  end
end

local aggroMover = T.Hud.MoverFor("aggro", AG.HOME)
AG.GetPosition, AG.MoveTo, AG.Nudge, AG.ResetPosition = aggroMover.Get, aggroMover.MoveTo, aggroMover.Nudge,
  aggroMover.Reset
AG.NUDGE = 10

function AG.Init()
  local saved = T.ReadSaved("aggro")
  aprefs = { show = false }
  if type(saved) == "table" then
    aprefs.show = saved.show == true
    aprefs.glue = saved.glue ~= false
    aprefs.pulled = saved.pulled ~= false
    aprefs.lost = saved.lost == true
    if type(saved.shade) == "number" then aprefs.shade = T.ShadeOf(saved.shade) end
    if type(saved.x) == "number" and type(saved.y) == "number" then aprefs.x, aprefs.y = saved.x, saved.y end
  end
  aRead, aHas, aFor, aOnYou, aAlertAt, aWasShown = { n = 0, entries = {} }, false, nil, nil, {}, false
  aGot, aReadAt = false, -math.huge
  aAlerts.list = {}            -- a switch's next character starts afresh (the running number kept)
  T.Hud.Register("aggro", AG)
  T.RegisterPeriodic(APERIODIC, AG.Poll, AG.POLL, true)
end

-- /toolbox aggro debug: what the game reports.
function AG.DebugLines()
  local lines = {}
  lines[1] = string.format("Aggro: setting %s%s, %s; %s", aprefs.show and "on" or "off",
    AG.Has() and "" or (" (" .. AG.NEEDS .. ")"), AG.Glued() and "in the Toolbelt" or "own strip",
    T.Hud.Debug("aggro"))
  if not AG.Has() then return lines end
  if not ShroudHasTarget() then
    lines[2] = "No target."
    return lines
  end
  local ok, raw = pcall(ShroudGetTargetAggro)
  if not ok then
    lines[2] = "ShroudGetTargetAggro failed: " .. tostring(raw)
    return lines
  end
  if raw == nil then
    lines[2] = "No list yet (nil: a player, no threat list, or the copy not arrived; try again in a moment)."
    return lines
  end
  lines[2] = "Attacking: " .. tostring(T.Field(raw, "target"))
  for i, e in ipairs(T.List(T.Field(raw, "entries"))) do
    lines[#lines + 1] = string.format("  %d %s: value %s, share %s%s%s", i, tostring(T.Field(e, "name")),
      tostring(T.Field(e, "value")), tostring(T.Field(e, "share")), T.Field(e, "you") == true and ", you" or "",
      T.Field(e, "unreachable") == true and ", unreachable" or "")
  end
  return lines
end

-- the meter's strip: built after the others, before the target (which goes last)
table.insert(T.Hud.ORDER, #T.Hud.ORDER, "aggro")
T.Hud.NAMES.aggro = "aggro meter"
T.Backup.KEYS[#T.Backup.KEYS + 1] = "aggro"

-- The Toolbelt page's Aggro section (config.lua builds it with its helpers `h`): the controls' ids in CONFIG_IDS.
AG.CONFIG_IDS = { "ag_pulled", "ag_lost", "ag_shade", "ag_shade_value" }

function AG.ConfigRows(h)
  local ui = h.UI
  return {
    h.heading("Aggro"),
    ui.Label{ text = "Your target's aggro list (the game's /verbose aggro), set to In Toolbelt or Own strip under What"
      .. " goes where. In the Toolbelt, one line under everything: who it's on, and how close the next one is (or"
      .. " you are) to taking it; hover it for the list. On its own strip, the whole list. It shows only in a"
      .. " group fight (alone, it is always you).", class = "dim", style = { whiteSpace = "wrap" } },
    ui.Toggle{ id = "ag_pulled", text = "Alert when you pull aggro", value = AG.GetPulled(),
      tooltip = AG.Has() and "An Aggro alert (Settings, Notifications) when your target turns to you"
        or AG.NEEDS,
      onChange = function(_, v) AG.SetPulled(v) end },
    ui.Toggle{ id = "ag_lost", text = "Alert when you lose aggro", value = AG.GetLost(),
      tooltip = AG.Has() and "An Aggro alert when your target turns away from you (for tanks)" or AG.NEEDS,
      onChange = function(_, v) AG.SetLost(v) end },
    h.shadeSlider("ag_shade", AG.GetShade(), "the aggro meter (its own strip)", function(n) AG.SetShade(n) end),
  }
end

function AG.ConfigSync(h)
  h.setValue("ag_pulled", AG.GetPulled())
  h.setValue("ag_lost", AG.GetLost())
  h.sliderValue("ag_shade", AG.GetShade())
  local on = AG.GetShow() and AG.Has()
  h.setEnabled("ag_pulled", on)
  h.setEnabled("ag_lost", on)
  h.setEnabled("ag_shade", on and not AG.Glued())
  h.setEnabled("toolbelt_aggro", AG.Has())
end

-- ---------------------------------------------------------------------------
-- The pet strip
-- ---------------------------------------------------------------------------
-- Toolbox.Pet (PE; owner, 2026-11-22; players asked for it, waiting on request 36 until API 49): your pet on a strip
-- of its own: its name, a health bar with the percent, and its effects at their own icon size (debuffs outlined red,
-- the game's wedge), debuffs first, then the soonest to end. From API 49 a click on an effect the game lets you
-- dismiss (ShroudCanDismissPetBuff: your pet commands, Pet Speed, Pet Strength, Pet Taunting Training) dismisses it,
-- as the pet bar's right-click does (ShroudDismissPetBuff, a gesture); the tooltip says which can.
-- Reads ShroudGetPetInfo every PE.POLL s and ShroudGetPetBuff every PE.BUFF_EVERY s while switched on (the game has
-- no pet event); icons by ShroudGetSkillIcon(RuneName), kept per name. Shown while a pet is out (and while settings
-- are open, to place it), or only in combat. A fixed pool of PE.SLOTS icons.
-- Saved var "pet": { show = bool (default false), combatOnly = bool, size = PE.SIZE_MIN..PE.SIZE_MAX (icons, default
-- PE.SIZE_DEFAULT), shade = 0..90, x, y }.
local PE = {}
Toolbox.Pet = PE

PE.API = 49                    -- dismissing (reading works on every client)
PE.FRAME_ID = "toolbox_pet"
PE.HOME = { 40, 700 }
PE.POLL = 0.5
PE.BUFF_EVERY = 1              -- the effects' read, seconds
PE.SLOTS = 6                   -- the element budget (test_stress: 1,500 with everything on); 3 pet commands and a few
PE.SIZE_MIN, PE.SIZE_MAX, PE.SIZE_DEFAULT = 20, 64, 32
PE.ICON_GAP = 2
PE.BAR_W = 120
PE.NAME_CHARS = 12
PE.HINT = "Pet"                -- shown while settings are open and no pet is out
PE.DISMISS_TIP = "Click to dismiss"
local PEPERIODIC = "toolbox_pet"

local peprefs = { show = false }
local peContent, peName, peBar, pePct, peIcons = nil, nil, nil, nil, nil
local peSlots = {}             -- j -> { row, icon, wedge, last fields }
local peLast = {}
local pet = nil                -- the last read: { name, hp, max } or nil (no pet)
local peEffects = { n = 0, list = {} }    -- PE.Collect's shape, reused
local peReadAt = -math.huge    -- T.Now() of the effects' last read
local peIcon = {}              -- rune name -> texture id (ShroudGetSkillIcon)
local peCanDismiss = {}        -- rune name -> bool, for the names in the last read
local peWasShown = false

local function peSave() T.Save("pet", peprefs) end

function PE.CanDismiss()
  return type(ShroudDismissPetBuff) == "function" and type(ShroudCanDismissPetBuff) == "function"
end

-- The pet's name as shown: its first line, without the owner the game adds ("kitty\n<shawn>" -> "kitty"). Pure.
function PE.Name(full)
  if type(full) ~= "string" then return "" end
  local nl = full:find("\n", 1, true)
  if nl then full = full:sub(1, nl - 1) end
  local lt = full:find("<", 1, true)
  if lt and lt > 1 then full = full:sub(1, lt - 1) end
  return T.Trim(full)
end

-- The pet's effects from ShroudGetPetBuff's runes (BB.ReadRunes' plain copies) into `out` (reused: { n, list = { {
-- name, id, debuff, left, total } } }): a rune's time left and length are its longest effect's; debuffs first, then the
-- soonest to end, lasting ones (no time) last. Pure.
local function byShown(a, b)
  if a.debuff ~= b.debuff then return a.debuff end
  local al, bl = a.left > 0 and a.left or math.huge, b.left > 0 and b.left or math.huge
  if al ~= bl then return al < bl end
  return a.name < b.name
end
function PE.Collect(runes, out)
  local n = 0
  for _, r in ipairs(runes or {}) do
    if type(r.RuneName) == "string" and r.RuneName ~= "" then
      local left, total = 0, 0
      for _, e in ipairs(r.Effects or {}) do
        if type(e.CurrentDuration) == "number" and e.CurrentDuration > left then left = e.CurrentDuration end
        if type(e.TotalDuration) == "number" and e.TotalDuration > total then total = e.TotalDuration end
      end
      n = n + 1
      local e = out.list[n] or {}
      out.list[n] = e
      e.name, e.id, e.debuff, e.left, e.total = r.RuneName, r.RuneId, r.IsDebuff == true, left, total
    end
  end
  for i = #out.list, n + 1, -1 do out.list[i] = nil end
  out.n = n
  table.sort(out.list, byShown)
  return out
end

function PE.GetShow() return peprefs.show == true end
function PE.GetCombatOnly() return peprefs.combatOnly == true end
function PE.GetSize() return peprefs.size or PE.SIZE_DEFAULT end
function PE.GetShade() return T.ShadeOf(peprefs.shade) end

-- For Toolbox.Hud: a strip while switched on; shown with a pet out (or settings open, to place it).
function PE.Wanted() return peprefs.show == true end
function PE.IsShown()
  if peprefs.show ~= true then return false end
  if T.Config.IsShown() then return true end
  if peprefs.combatOnly and not T.BuffBar.InCombatWindow() then return false end
  return pet ~= nil
end

function PE.Metrics()
  local font = T.Window.GetFont()
  local line = math.ceil(font * 1.15) + 1
  local size = PE.GetSize()
  local m = { font = font, line = line, size = size, gap = math.max(3, math.floor(font / 3)), barW = PE.BAR_W,
              barH = math.max(6, math.floor(line * 0.6 + 0.5)), nameW = math.ceil(font * 0.6 * PE.NAME_CHARS),
              pctW = math.ceil(font * 2.6) }
  m.edge = T.Window.LookEdge()                 -- a bar look's slot each side (0 flat)
  m.headW = m.nameW + m.gap + m.barW + 2 * m.edge + m.gap + m.pctW
  return m
end

function PE.BuildContent()
  local m = PE.Metrics()
  local slots, made = {}, {}
  for j = 1, PE.SLOTS do      -- an effect: its icon (its click dismisses; its tooltip shows) and the game's wedge
    local icon = UI.Image{ id = "pe_fxi_" .. j, width = m.size, height = m.size,
      onClick = function() PE.Click(j) end }
    local wedge = T.BuffBar.WedgeCarrier(m.size)
    slots[j] = UI.Row{ id = "pe_fx_" .. j, visible = false, style = { width = m.size, height = m.size,
      marginLeft = j == 1 and 0 or PE.ICON_GAP, backgroundColor = "#00000066", borderWidth = 0, borderColor = "@red" },
      children = { icon, wedge } }
    made[j] = { row = slots[j], icon = icon, wedge = wedge }
  end
  peContent = UI.Column{ id = "pet", style = { backgroundColor = T.ShadeColor(T.ShadeOf(peprefs.shade)),
    borderRadius = 3, padding = 3 }, children = {
      UI.Row{ style = { alignItems = "center", height = m.line, minHeight = m.line, maxHeight = m.line }, children = {
        UI.Label{ id = "pe_name", text = PE.HINT, class = "text", style = T.Window.TextStyle({ width = m.nameW,
          marginLeft = 0, marginRight = 0, whiteSpace = "nowrap" }, m.font, 1) },
        T.Window.LookBar({ id = "pe_hp", color = "@red", w = m.barW, h = m.barH,
          place = { marginLeft = m.gap } }).el,
        UI.Label{ id = "pe_pct", text = "", class = "text", style = T.Window.TextStyle({ width = m.pctW,
          marginLeft = m.gap, marginRight = 0, whiteSpace = "nowrap", textAlign = "right" }, m.font, 1) },
      } },
      UI.Row{ id = "pe_icons", visible = false, style = { marginTop = m.gap }, children = slots },
    } }
  peName, peBar, pePct = peContent:Find("pe_name"), peContent:Find("pe_hp"), peContent:Find("pe_pct")
  peIcons = peContent:Find("pe_icons")
  peSlots = made
  peLast = {}
  PE.Fill()
  return peContent
end

function PE.Unbuilt()
  peContent, peName, peBar, pePct, peIcons, peSlots, peLast = nil, nil, nil, nil, nil, {}, {}
end

local function shownIcons() return pet and math.min(peEffects.n, PE.SLOTS) or 0 end

function PE.ContentSize()
  local m = PE.Metrics()
  local n = shownIcons()
  local w, h = m.headW, m.line
  if n > 0 then
    w = math.max(w, n * m.size + (n - 1) * PE.ICON_GAP)
    h = h + m.gap + m.size
  end
  return w + 6, h + 6
end

local function peSet(key, value, element, method)
  if peLast[key] == value then return end
  peLast[key] = value
  element[method](element, value)
end

-- One effect's tooltip: its name, a debuff, the time left to the minute, and whether a click dismisses it.
function PE.Tooltip(e, dismiss)
  local parts = { e.name }
  if e.debuff then parts[#parts + 1] = "Debuff" end
  local left = T.BuffBar.CoarseLeft(e.left)
  if left ~= "" then parts[#parts + 1] = left end
  if dismiss then parts[#parts + 1] = PE.DISMISS_TIP end
  return table.concat(parts, "\n")
end

local function iconOf(name)
  local tex = peIcon[name]
  if tex == nil then
    tex = -1
    if type(ShroudGetSkillIcon) == "function" then
      local ok, v = pcall(ShroudGetSkillIcon, name)
      if ok and type(v) == "number" then tex = v end
    end
    peIcon[name] = tex
  end
  return tex
end

function PE.Fill()
  if not peContent then return end
  local since = T.Now() - peReadAt
  if pet then
    peSet("name", pet.name ~= "" and pet.name or "Your pet", peName, "SetText")
    local frac = pet.max > 0 and math.max(0, math.min(1, pet.hp / pet.max)) or 0
    peSet("hp", frac, peBar, "SetValue")
    peSet("pct", math.floor(frac * 100 + 0.5) .. "%", pePct, "SetText")
  else
    peSet("name", PE.HINT, peName, "SetText")
    peSet("hp", 0, peBar, "SetValue")
    peSet("pct", "", pePct, "SetText")
  end
  local n = shownIcons()
  T.SetVisible(peIcons, n > 0)
  for j, slot in ipairs(peSlots) do
    local e = j <= n and peEffects.list[j] or nil
    if e then
      local tex = iconOf(e.name)
      if tex ~= slot.tex then
        slot.tex = tex
        if tex >= 0 then slot.icon:SetTexture(tex) end
      end
      T.SetVisible(slot.icon, tex >= 0)
      if e.debuff ~= slot.debuff then
        slot.debuff = e.debuff
        slot.row:SetStyle{ borderWidth = e.debuff and 2 or 0 }
      end
      if e.name ~= slot.name then
        slot.name = e.name
        T.BuffBar.SetTimer(slot, nil)                -- another effect in this slot: its own wedge
      end
      local left = e.left > 0 and math.max(0.01, e.left - since) or 0
      local tip = PE.Tooltip({ name = e.name, debuff = e.debuff, left = left }, peCanDismiss[e.name] == true)
      if tip ~= slot.tip then
        slot.tip = tip
        slot.icon:SetTooltip(tip)
      end
      T.BuffBar.SetTimer(slot, left, e.total)
    elseif slot.name then
      slot.name = nil
      T.BuffBar.SetTimer(slot, nil)
    end
    T.SetVisible(slot.row, e ~= nil)
  end
end

-- Reads the pet (and its effects when due, or `buffsNow`). Returns whether what's shown changed size.
local function readPet(buffsNow)
  local had, count = pet ~= nil, shownIcons()
  local ok, info = pcall(ShroudGetPetInfo)
  if ok and info ~= nil then
    local hp, max = T.Field(info, "CurrentHealth"), T.Field(info, "MaxHealth")
    pet = pet or {}
    pet.name = PE.Name(T.Field(info, "Name"))
    pet.hp = type(hp) == "number" and hp or 0
    pet.max = type(max) == "number" and max or 0
  else
    pet = nil
  end
  local now = T.Now()
  if pet and (buffsNow or now - peReadAt >= PE.BUFF_EVERY) then
    peReadAt = now
    local okB, raw = pcall(ShroudGetPetBuff)
    PE.Collect(okB and raw ~= nil and T.BuffBar.ReadRunes(raw) or nil, peEffects)
    local can = {}
    if PE.CanDismiss() then
      for i = 1, math.min(peEffects.n, PE.SLOTS) do
        local name = peEffects.list[i].name
        local was = peCanDismiss[name]
        if was == nil then
          local okC, v = pcall(ShroudCanDismissPetBuff, name)
          was = okC and v == true
        end
        can[name] = was
      end
    end
    peCanDismiss = can
  elseif not pet then
    peEffects.n = 0
    for i = #peEffects.list, 1, -1 do peEffects.list[i] = nil end
    peCanDismiss = {}
  end
  return had ~= (pet ~= nil) or count ~= shownIcons()
end

-- From the periodic.
function PE.Poll(buffsNow)
  if peprefs.show ~= true then return end
  local resized = readPet(buffsNow == true)
  local isShown = PE.IsShown()
  if resized or isShown ~= peWasShown then
    peWasShown = isShown
    T.Hud.Refresh()
  end
  PE.Fill()
end

-- A click on effect j (a gesture): dismissed when the game allows it (API 49).
function PE.Click(j)
  local e = j <= shownIcons() and peEffects.list[j] or nil
  if not e or not PE.CanDismiss() then return end
  local okC, can = pcall(ShroudCanDismissPetBuff, e.name)
  if not (okC and can == true) then
    T.Print(e.name .. " can't be dismissed (only your pet commands can).")
    return
  end
  local ok, done, why = pcall(ShroudDismissPetBuff, e.name)
  if ok and done == true then
    peCanDismiss[e.name] = nil
    PE.Poll(true)
  else
    T.Print("Couldn't dismiss " .. e.name .. ": " .. tostring(ok and why or done) .. ".")
  end
end

-- ---------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------

function PE.SetShow(on)
  peprefs.show = on == true
  peSave()
  T.Hud.Build(true)
  PE.Poll(true)
  T.Config.Sync()
end

function PE.SetCombatOnly(on)
  peprefs.combatOnly = on == true
  peSave()
  PE.Poll()
  T.Config.Sync()
end

function PE.SetSize(n)
  n = math.floor(tonumber(n) or PE.SIZE_DEFAULT)
  n = math.max(PE.SIZE_MIN, math.min(PE.SIZE_MAX, n))
  if n == PE.GetSize() then return end
  peprefs.size = n
  peSave()
  if peContent then T.Hud.Rebuild("pet") end
  T.Config.Sync()
end

function PE.SetShade(n)
  peprefs.shade = T.ShadeOf(n)
  peSave()
  if peContent then peContent:SetStyle{ backgroundColor = T.ShadeColor(peprefs.shade) } end
  T.Config.Sync()
end

-- The General text size changed (T.Window.ApplyText).
function PE.ApplyText()
  if peContent then T.Hud.Rebuild("pet") end
end

function PE.GetSavedPosition() return peprefs.x, peprefs.y end
function PE.SavePosition(x, y)
  if x ~= peprefs.x or y ~= peprefs.y then
    peprefs.x, peprefs.y = x, y
    peSave()
  end
end

local petMover = T.Hud.MoverFor("pet", PE.HOME)
PE.GetPosition, PE.MoveTo, PE.Nudge, PE.ResetPosition = petMover.Get, petMover.MoveTo, petMover.Nudge, petMover.Reset
PE.NUDGE = 10

function PE.Init()
  local saved = T.ReadSaved("pet")
  peprefs = { show = false }
  if type(saved) == "table" then
    peprefs.show = saved.show == true
    peprefs.combatOnly = saved.combatOnly == true
    if type(saved.size) == "number" then
      peprefs.size = math.max(PE.SIZE_MIN, math.min(PE.SIZE_MAX, math.floor(saved.size)))
    end
    if type(saved.shade) == "number" then peprefs.shade = T.ShadeOf(saved.shade) end
    if type(saved.x) == "number" and type(saved.y) == "number" then peprefs.x, peprefs.y = saved.x, saved.y end
  end
  pet, peReadAt, peIcon, peCanDismiss, peWasShown = nil, -math.huge, {}, {}, false
  peEffects = { n = 0, list = {} }
  T.Hud.Register("pet", PE)
  T.RegisterPeriodic(PEPERIODIC, PE.Poll, PE.POLL, true)
end

-- /toolbox pet debug: what the game reports.
function PE.DebugLines()
  local lines = { string.format("Pet strip: setting %s%s; %s", peprefs.show and "on" or "off",
    PE.CanDismiss() and "" or " (dismissing needs Lua API " .. PE.API .. ")", T.Hud.Debug("pet")) }
  local ok, info = pcall(ShroudGetPetInfo)
  if not ok or info == nil then
    lines[2] = "No pet out (ShroudGetPetInfo: " .. tostring(ok and info or info) .. ")."
    return lines
  end
  lines[2] = string.format("\"%s\": health %s / %s, summon %s", (tostring(T.Field(info, "Name")):gsub("\n", "\\n")),
    tostring(T.Field(info, "CurrentHealth")), tostring(T.Field(info, "MaxHealth")), tostring(T.Field(info, "isSummon")))
  local okB, raw = pcall(ShroudGetPetBuff)
  local runes = okB and raw ~= nil and T.BuffBar.ReadRunes(raw) or {}
  lines[3] = #runes .. " effects"
  for _, r in ipairs(runes) do
    local left = 0
    for _, e in ipairs(r.Effects) do
      if type(e.CurrentDuration) == "number" and e.CurrentDuration > left then left = e.CurrentDuration end
    end
    local can = "?"
    if PE.CanDismiss() then
      local okC, v = pcall(ShroudCanDismissPetBuff, r.RuneName)
      can = tostring(okC and v)
    end
    lines[#lines + 1] = string.format("  %s (id %s)%s, %s s left, icon %s, can dismiss %s", r.RuneName,
      tostring(r.RuneId), r.IsDebuff == true and ", debuff" or "", tostring(math.floor(left)),
      tostring(iconOf(r.RuneName)), can)
  end
  return lines
end

-- the pet's strip: built after the others, before the target (which goes last)
table.insert(T.Hud.ORDER, #T.Hud.ORDER, "pet")
T.Hud.NAMES.pet = "pet"
T.Backup.KEYS[#T.Backup.KEYS + 1] = "pet"

-- The Health bars page's Pet section (config.lua builds it with its helpers `h`): the controls' ids in CONFIG_IDS.
PE.CONFIG_IDS = { "pe_show", "pe_combat", "pe_size", "pe_size_value", "pe_shade", "pe_shade_value" }

function PE.ConfigRows(h)
  local ui = h.UI
  return {
    h.heading("Pet"),
    ui.Label{ text = "Your pet on a strip of its own: its name and health, and its effects at their own icon size"
      .. " (debuffs outlined red). On newer game clients (Lua API " .. PE.API .. "), click one of your pet commands"
      .. " (Pet Speed, Pet Strength, Pet Taunting Training) to dismiss it. It shows while your pet is out.",
      class = "dim", style = { whiteSpace = "wrap" } },
    ui.Toggle{ id = "pe_show", text = "Show the pet strip", value = PE.GetShow(),
      tooltip = "Your pet's health and effects, while it's out", onChange = function(_, v) PE.SetShow(v) end },
    ui.Toggle{ id = "pe_combat", text = "Only during combat", value = PE.GetCombatOnly(),
      tooltip = "Hidden out of combat (and shown a little after it, as the Toolbelt)",
      onChange = function(_, v) PE.SetCombatOnly(v) end },
    h.slider("pe_size", "Icon size", PE.SIZE_MIN, PE.SIZE_MAX, 2, PE.GetSize(), "The pet's effect icons, in pixels",
      function(n) PE.SetSize(n) end),
    h.shadeSlider("pe_shade", PE.GetShade(), "the pet strip", function(n) PE.SetShade(n) end),
  }
end

function PE.ConfigSync(h)
  h.setValue("pe_show", PE.GetShow())
  h.setValue("pe_combat", PE.GetCombatOnly())
  h.sliderValue("pe_size", PE.GetSize())
  h.sliderValue("pe_shade", PE.GetShade())
  local on = PE.GetShow()
  h.setEnabled("pe_combat", on)
  h.setEnabled("pe_size", on)
  h.setEnabled("pe_shade", on)
end
