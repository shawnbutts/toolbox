-- Toolbox: ui.lua
-- The "XP Detailed" window (/toolbox xpdetailed), built with Shroud.UI. Internally
-- Toolbox.Window with id "toolbox_xp" and saved var "window" (kept from when it was
-- the only XP window, so players keep their position and settings). Updated from the 1-second
-- periodic in core.lua, never per frame.

local T = Toolbox
local W = {}
Toolbox.Window = W

local UI = T.UI   -- Shroud.UI (core.lua); reading it at top level is allowed, constructors are not
local WINDOW_ID = "toolbox_xp"

local win = nil        -- window handle, rebuilt in ShroudOnStart after every reload
local el = {}          -- element handles by id
local prefs = { open = false }   -- open = pinned by the player (/toolbox xpdetailed, settings)
local popup = false              -- shown only because the XP (compact) window is hovered

W.FONT_MIN, W.FONT_MAX, W.FONT_DEFAULT = 9, 32, 12   -- fontSize range from the Shroud.UI docs
-- Shroud.UI has no line-height style, so each text line gets an explicit height:
-- the glyph box (about 1.15 x fontSize) plus W.spacing pixels, with no vertical margins.
W.SPACING_MIN, W.SPACING_MAX, W.SPACING_DEFAULT = 0, 12, 2

local function rateText(n)
  return T.FormatNumber(n) .. "/h"
end

-- Labels whose size and line height follow prefs.font / prefs.spacing (the Reset
-- button follows the font only).
local TEXT_IDS = { "elapsed", "session_extra" }
for _, track in ipairs(T.XP.TRACKS) do
  for _, suffix in ipairs({ "_head", "_gain", "_spent", "_eta", "_chart_note" }) do
    TEXT_IDS[#TEXT_IDS + 1] = track.key .. suffix
  end
end

-- Side gutter, set on each section rather than relying on the window body's padding
-- reaching inside the Scroll (the progress bars ran to the window edge without it).
W.GUTTER = 10

local function fontSize()
  return prefs.font or W.FONT_DEFAULT
end

local function spacing()
  return prefs.spacing or W.SPACING_DEFAULT
end

-- Height of one text line at the current font size and spacing (or font size `f`, spacing `sp`).
function W.LineHeight(f, sp)
  return math.ceil((f or fontSize()) * 1.15) + (sp or spacing())
end

-- Size and line height for a text label. The height is pinned with minHeight and
-- maxHeight too: a theme class can set its own minimum height, which would win over
-- a smaller `height` and make small spacing values do nothing.
-- `f` and `sp` override the font size and spacing (the notification HUD has its own).
function W.LineStyle(f, sp)
  f = f or fontSize()
  local h = W.LineHeight(f, sp)
  return { fontSize = f, height = h, minHeight = h, maxHeight = h }
end

-- Style for a text label: LineStyle plus no vertical margins or padding.
-- `extra` adds or overrides keys; `f` and `sp` override the font size and spacing. Shared with the other windows.
function W.TextStyle(extra, f, sp)
  local style = W.LineStyle(f, sp)
  style.marginTop, style.marginBottom, style.paddingTop, style.paddingBottom = 0, 0, 0, 0
  for k, v in pairs(extra or {}) do style[k] = v end
  return style
end

local function barHeight()
  return math.max(4, math.floor(fontSize() / 2))
end

-- The last hour as a column chart under each track: W.CHART_COLS columns of XP gained, bottom
-- aligned (the same layout as Combat Detailed's timeline, which works in game).
-- 3-minute columns over the last hour (30 two-minute ones to 1.11.0: the element budget, owner 2026-12-01), as wide
-- in all as before
W.CHART_COLS, W.CHART_SPAN = 20, 3600
W.CHART_COL_W, W.CHART_GAP, W.CHART_H = 8, 1, 24
W.CHART_COLORS = { a = "@gold", p = "@green" }
local chartCols = {}                          -- track key -> the column blocks
local chartShown = {}                         -- track key -> the height each column shows
-- What each chart was last drawn from: redrawn only when a sample is added or changes, a column
-- rolls over, or the net option changes (not every second).
local chartDrawn = {}

-- One element per column (the element-creation cap): a block pushed down by its top margin so it
-- stands on the baseline. An empty column is a transparent 1 px block, not hidden: hidden elements
-- take no room and the others would slide left.
W.CHART_EMPTY = "#00000000"

local function columnStyle(h, color)
  if h <= 0 then return { height = 1, marginTop = W.CHART_H - 1, backgroundColor = W.CHART_EMPTY } end
  return { height = h, marginTop = W.CHART_H - h, backgroundColor = color }
end

local function chart(track)
  local k = track.key
  local cols = {}
  chartCols[k], chartShown[k], chartDrawn[k] = {}, {}, nil
  for i = 1, W.CHART_COLS do
    local style = columnStyle(0)
    style.width, style.marginLeft = W.CHART_COL_W, i > 1 and W.CHART_GAP or 0
    cols[i] = UI.Column{ style = style }
    chartCols[k][i] = cols[i]
  end
  return UI.Row{ id = k .. "_chart", style = { marginTop = 2, height = W.CHART_H, alignItems = "start" },
    children = cols }
end

local function trackRows(track)
  local k = track.key
  return UI.Column{ style = { marginTop = 3, paddingLeft = W.GUTTER, paddingRight = W.GUTTER },
    children = {
      UI.Label{ id = k .. "_head", text = track.name, class = "heading", style = W.TextStyle() },
      UI.Bar{ id = k .. "_bar", value = 0, color = "@gold",
        style = { height = barHeight(), marginTop = 1, marginBottom = 1 } },
      UI.Label{ id = k .. "_gain", text = "", class = "text", style = W.TextStyle() },
      UI.Label{ id = k .. "_spent", text = "", class = "text", style = W.TextStyle(),
        tooltip = "Experience your skills took from the " .. track.name:lower() .. " pool this session, its rate, "
          .. "and how the unspent pool moved. Worked out from what you earned and the pool: the game doesn't report "
          .. "it. A session already running when Toolbox gained this counts from the time shown (\"since 14:05\"). "
          .. "Skills set to Off take nothing (Skill activity's Pause skills)." },
      UI.Label{ id = k .. "_eta", text = "", class = "text", style = W.TextStyle() },
      chart(track),
      UI.Label{ id = k .. "_chart_note", text = "", class = "dim", style = W.TextStyle() },
    } }
end

-- Puts a track's last hour into its chart, scaled to the busiest column.
local function fillChart(s, k, now, net)
  local cur = T.XP.Current(s)
  local sig = #s.samples .. ":" .. cur.t .. ":" .. cur[k] .. ":" .. (cur["l" .. k] or 0) .. ":"
    .. math.floor(now / (W.CHART_SPAN / W.CHART_COLS)) .. ":" .. tostring(net) .. ":" .. s.start
  if chartDrawn[k] == sig then return end
  chartDrawn[k] = sig
  local series = T.XP.Series(s, k, now, W.CHART_COLS, W.CHART_SPAN, net)
  local peak = 0
  for _, g in ipairs(series) do
    if g and g > peak then peak = g end
  end
  for i, block in ipairs(chartCols[k] or {}) do
    local g = series[i]
    local h = (g and peak > 0) and math.floor(W.CHART_H * math.max(0, g) / peak + 0.5) or 0
    if h ~= chartShown[k][i] then
      chartShown[k][i] = h
      block:SetStyle(columnStyle(h, W.CHART_COLORS[k] or "@gold"))
    end
  end
  local per = W.CHART_SPAN / W.CHART_COLS
  el[k .. "_chart_note"]:SetText("Last hour, " .. math.floor(per / 60) .. "-min columns; best "
    .. T.FormatNumber(peak * 3600 / per) .. "/h")
end

local makeWindow = nil           -- (below)
-- XP Detailed, built through T.BuildOrDrop: a build the creation cap stops part way leaves nothing
-- alive (review 74); the error goes on to the caller as before.
local function build()
  local ok, err = pcall(T.BuildOrDrop, makeWindow)
  if not ok then
    win = nil
    error(err, 0)
  end
end
makeWindow = function()
  local f = fontSize()
  local rows = { UI.Label{ id = "session_extra", text = "", class = "dim",
    tooltip = "Skill levels gained (trained levels) and deaths this session",
    style = W.TextStyle{ paddingLeft = W.GUTTER, paddingRight = W.GUTTER } } }
  for _, track in ipairs(T.XP.TRACKS) do rows[#rows + 1] = trackRows(track) end

  win = UI.Window{
    id = WINDOW_ID, title = "XP Detailed",
    -- Only the first open uses width/height: the host remembers the size the player drags it to.
    width = 250, height = 200, minWidth = 160, minHeight = 60,
    x = prefs.x or T.Window.DEFAULT_X, y = prefs.y or T.Window.DEFAULT_Y,   -- never nil in a spec
    escCloses = true,
    onClose = function()
      prefs.open = false
      popup = false
      W.SavePrefs()
      T.Compact.PopupClosed()
      T.Config.Sync()
    end,
    -- Hover is reported on the window and its two sections, so the pop-up stays up
    -- whichever way the host reports entering a child (see Toolbox.Compact).
    onHover = function(_, over) T.Compact.PopupHover("window", over) end,
    style = { paddingTop = 6, paddingBottom = 6 },
    children = {
      UI.Row{
        id = "header",
        onHover = function(_, over) T.Compact.PopupHover("header", over) end,
        style = { alignItems = "center", paddingLeft = W.GUTTER, paddingRight = W.GUTTER },
        children = {
          UI.Label{ id = "elapsed", text = "", class = "title", style = W.TextStyle{ flexGrow = 1 } },
          UI.Button{ id = "reset", text = "Reset", tooltip = "Start a new XP session", style = { fontSize = f },
            onClick = function() T.Dispatch("reset") end },
        },
      },
      -- Scrolls when the player makes the window smaller than its content.
      UI.Scroll{ id = "body", style = { flexGrow = 1 }, children = rows,
        onHover = function(_, over) T.Compact.PopupHover("body", over) end },
    },
  }

  el = { reset = win:Find("reset") }
  for _, id in ipairs(TEXT_IDS) do el[id] = win:Find(id) end
  for _, track in ipairs(T.XP.TRACKS) do el[track.key .. "_bar"] = win:Find(track.key .. "_bar") end
end

-- Sets the text size (W.FONT_MIN..W.FONT_MAX) and remembers it. Returns false when out of range.
function W.SetFont(n)
  if type(n) ~= "number" or n ~= math.floor(n) or n < W.FONT_MIN or n > W.FONT_MAX then return false end
  prefs.font = n
  W.SavePrefs()
  W.ApplyText()
  return true
end

function W.GetFont()
  return fontSize()
end

-- Sets the extra pixels per text line (W.SPACING_MIN..W.SPACING_MAX). Returns false when out of range.
function W.SetSpacing(n)
  if type(n) ~= "number" or n ~= math.floor(n) or n < W.SPACING_MIN or n > W.SPACING_MAX then return false end
  prefs.spacing = n
  W.SavePrefs()
  W.ApplyText()
  return true
end

function W.GetSpacing()
  return spacing()
end

-- Bar looks (owner, 2026-12-04, 18 test rounds: AGENTS.md "Bar looks"): a picture of white and black shading over a
-- bar, so it looks glossy, raised or sunken in any color. The look's bar sits in a slot that is itself a Column
-- holding the bar and the picture over it (pulled up by a negative top margin): 3 elements in place of the bar's 1.
-- toolbox/bars.png (art/gloss.py): per look a full-size and a small band, 1024 x 16 in 20 rows, the same all the
-- way across. The game keeps a picture's proportions and clamps uv to the texture, so the picture is shown through
-- a uv rectangle of the bar's proportions, a hair wider (W.LOOK_BIAS: it then always fills the width).
-- "flat" = the plain bar. Setting `look` in `window` (General page); used by the health bars, the target and the pet.
W.LOOKS = {
  { key = "flat", label = "Flat" },
  { key = "glossy", label = "Glossy" },
  { key = "glass", label = "Glass" },
  { key = "soft", label = "Soft" },
  { key = "satin", label = "Satin" },
  { key = "raised", label = "Raised" },
  { key = "sunken", label = "Sunken" },
}
W.LOOK_DEFAULT = "flat"
W.LOOK_PATH = "toolbox/bars.png"
W.LOOK_TEX_W, W.LOOK_TEX_H, W.LOOK_BAND = 1024, 240, 16
W.LOOK_BIAS = 1.01
W.LOOK_SMALL_BELOW = 11            -- bars thinner than this use the small band (less shine, more shade)
W.LOOK_EDGE = 2                    -- the slot's padding and border, each side
W.LOOK_RADIUS = 3                  -- the bar's corners (the owner's pick); the slot's one more
W.LOOK_SLOT_COLOR, W.LOOK_EDGE_COLOR = "#00000060", "#ffffff30"

local lookTex = nil                -- the picture's texture id, -1 when it wouldn't load

function W.GetLook()
  local key = prefs and prefs.look
  for _, l in ipairs(W.LOOKS) do
    if l.key == key then return key end
  end
  return W.LOOK_DEFAULT
end

-- The look's label for a key, and the key for a label (the settings dropdown).
function W.LookLabel(key)
  for _, l in ipairs(W.LOOKS) do
    if l.key == key then return l.label end
  end
  return nil
end
function W.LookKey(label)
  for _, l in ipairs(W.LOOKS) do
    if l.label == label or l.key == label then return l.key end
  end
  return nil
end

local function lookTexture()
  if lookTex == nil then
    local ok, id = pcall(ShroudLoadTexture, W.LOOK_PATH)
    lookTex = (ok and type(id) == "number" and id > 0) and id or -1
  end
  return lookTex
end

-- The look in use: nil for flat, or when its picture is missing (the plain bar then).
function W.LookInUse()
  local key = W.GetLook()
  if key == "flat" or lookTexture() <= 0 then return nil end
  return key
end

-- Sets the look (a W.LOOKS key or label) and rebuilds the bars that use it. Returns false for an unknown one.
function W.SetLook(key)
  key = W.LookKey(key)
  if not key then return false end
  if key == W.GetLook() then return true end
  prefs.look = key
  W.SavePrefs()
  if T.Hud and T.Hud.RebuildLooks then T.Hud.RebuildLooks() end
  if T.Config then T.Config.Sync() end
  return true
end

-- The uv rectangle of look `key`'s band for a bar w x h.
function W.LookUV(key, w, h)
  local index = 0
  for i, l in ipairs(W.LOOKS) do
    if l.key == key then index = i - 2 end          -- flat has no band
  end
  local band = index * 2 + (h < W.LOOK_SMALL_BELOW and 1 or 0)
  local ratio = (w > 0 and h > 0) and (w / h) or 1
  return { 0, (band * 20 + 2) / W.LOOK_TEX_H, ratio * W.LOOK_BAND / W.LOOK_TEX_W * W.LOOK_BIAS,
    W.LOOK_BAND / W.LOOK_TEX_H }
end

-- The slot's style for a bar w x h (the bar's own size inside it), with `place` (its margins in its row).
local function lookSlotStyle(w, h, place)
  local s = { width = w + 2 * W.LOOK_EDGE, height = h + 2 * W.LOOK_EDGE, minHeight = h + 2 * W.LOOK_EDGE,
    maxHeight = h + 2 * W.LOOK_EDGE, padding = 1, borderWidth = 1, backgroundColor = W.LOOK_SLOT_COLOR,
    borderColor = W.LOOK_EDGE_COLOR, borderRadius = W.LOOK_RADIUS + 1, flexShrink = 0 }
  for k, v in pairs(place or {}) do s[k] = v end
  return s
end

-- The bar's own style: w x h, turned `rotate` degrees when given, with `place` when flat (it is then the element in
-- the row) or no margins inside a slot.
local function lookBarStyle(w, h, rotate, place, inSlot)
  local s = { width = w, height = h, minHeight = h, maxHeight = h }
  if rotate then s.rotate = rotate end
  if inSlot then
    s.borderRadius, s.marginLeft, s.marginRight, s.marginTop, s.marginBottom = W.LOOK_RADIUS, 0, 0, 0, 0
  else
    for k, v in pairs(place or {}) do s[k] = v end
  end
  return s
end

-- A bar, in the look in use. spec: { id, color, tooltip, visible, w, h, rotate, place = { margins } }. Returns a
-- handle: { el = the element to add (the slot, or the bar itself when flat), bar = the Bar (SetValue / SetColor /
-- tooltip), pic = the picture or nil }. With a look the slot is the bar plus W.LOOK_EDGE each side: callers make
-- room with W.LookEdge(). Show or hide it through the handle's `el`.
function W.LookBar(spec)
  local look = W.LookInUse()
  local barSpec = { value = 0, color = spec.color, style = lookBarStyle(spec.w, spec.h, spec.rotate, spec.place,
    look ~= nil) }
  if spec.id then barSpec.id = spec.id end
  if spec.tooltip then barSpec.tooltip = spec.tooltip end
  if not look then
    if spec.visible ~= nil then barSpec.visible = spec.visible end
    local b = UI.Bar(barSpec)
    return { el = b, bar = b }
  end
  local b = UI.Bar(barSpec)
  local pic = UI.Image{ texture = lookTexture(), width = spec.w, height = spec.h, uv = W.LookUV(look, spec.w, spec.h),
    style = { marginTop = -spec.h, marginLeft = 0, marginRight = 0, flexShrink = 0 } }
  local slotSpec = { style = lookSlotStyle(spec.w, spec.h, spec.place), children = { b, pic } }
  if spec.visible ~= nil then slotSpec.visible = spec.visible end
  if spec.id then slotSpec.id = spec.id .. "_slot" end
  return { el = UI.Column(slotSpec), bar = b, pic = pic, look = look }
end

-- The room a look's slot adds each side (0 when flat).
function W.LookEdge()
  return W.LookInUse() and W.LOOK_EDGE or 0
end

-- Resizes a W.LookBar handle in place: the bar's new w x h (and rotate, place).
function W.SizeLookBar(h, w, ht, rotate, place)
  if not h then return end
  if not h.pic then
    h.bar:SetStyle(lookBarStyle(w, ht, rotate, place, false))
    return
  end
  h.bar:SetStyle(lookBarStyle(w, ht, rotate, place, true))
  h.el:SetStyle(lookSlotStyle(w, ht, place))
  h.pic:SetStyle{ width = w, height = ht, marginTop = -ht }
  local uv = W.LookUV(h.look, w, ht)
  h.pic:SetUV(uv[1], uv[2], uv[3], uv[4])
end

-- "Subtract XP lost": XP windows and today's XP show the net change (losses subtracted, can be
-- negative) instead of gains only (the default). Owner's option, 2026-09-28.
function W.GetNet() return prefs.net == true end

function W.SetNet(on)
  prefs.net = on == true
  W.SavePrefs()
  T.RefreshViews()
  T.Config.Sync()
end

-- A label in this window while it is shown (for measuring), else nil.
function W.SampleLabel()
  return W.IsShown() and el.elapsed or nil
end

-- The height the game actually laid one text line out at, from the first shown
-- window, and that window's name. nil when no window is shown or not laid out yet.
function W.MeasureLine()
  local sources = {
    { "XP Detailed", W.SampleLabel }, { "XP", T.Compact.SampleLabel },
    { "Today", T.Daily.SampleLabel }, { "Loot Tracker", T.DailyDetail.SampleLabel },
  }
  for _, src in ipairs(sources) do
    local label = src[2]()
    if label then
      local _, h = label:GetSize()
      if type(h) == "number" then return math.floor(h + 0.5), src[1] end
    end
  end
  return nil
end

-- A dropdown left to size itself is as wide as its value, and its open list no wider: a longer choice was cut off
-- (the planner's Show list, owner 2026-10-23; the Loot Tracker's, 2026-10-27). So every dropdown is made through
-- W.Dropdown and refilled through W.SetChoices: at least as wide as its longest choice (W.CHOICE_CHAR of the text
-- size a character, plus W.CHOICE_ARROW for the arrow), at most `cap` (W.CHOICES_MAX: a long recipe or effect name
-- mustn't push a window's buttons out). The dropdown draws in the theme's font, not the General text size (review
-- 68): measured at the larger of the two, and set again when the General size changes (W.ApplyText, W.RefitChoices).
-- At least W.CHOICES_MIN (owner, 2026-12-04: the Bar style dropdown, 79 px for "Glossy", showed its choice one letter
-- a line in game; the ones that worked were all wider, "HUD strip" about 104 px).
W.CHOICE_CHAR, W.CHOICE_ARROW, W.CHOICES_MAX, W.CHOICES_MIN = 0.7, 28, 300, 110
function W.ChoicesWidth(choices, cap)
  local longest = 0
  for _, c in ipairs(choices) do longest = math.max(longest, #tostring(c)) end
  local font = math.max(W.GetFont(), W.FONT_DEFAULT)
  local w = math.max(math.ceil(longest * font * W.CHOICE_CHAR) + W.CHOICE_ARROW, W.CHOICES_MIN)
  return math.min(w, cap or W.CHOICES_MAX)
end

local fitted = setmetatable({}, { __mode = "k" })   -- dropdown -> { choices, cap }, for W.RefitChoices

-- `ui` is Shroud.UI or config's stand-in (C.Helpers' UI), which records the spec for the settings search.
function W.Dropdown(ui, spec, cap)
  local style = {}
  for k, v in pairs(spec.style or {}) do style[k] = v end
  style.minWidth = math.max(style.minWidth or 0, W.ChoicesWidth(spec.choices, cap))
  spec.style = style
  local drop = ui.Dropdown(spec)
  fitted[drop] = { choices = spec.choices, cap = cap }
  return drop
end

function W.SetChoices(drop, choices, cap)
  drop:SetChoices(choices)
  local f = fitted[drop]
  if f then f.choices = choices; cap = cap or f.cap; f.cap = cap
  else fitted[drop] = { choices = choices, cap = cap } end
  T.SetStyle(drop, { minWidth = W.ChoicesWidth(choices, cap) })
end

local function refit(drop, f)
  T.SetStyle(drop, { minWidth = W.ChoicesWidth(f.choices, f.cap) })
end

-- After a text size change; a dropdown whose window is gone raises, and is forgotten (so is a settings search
-- record, which has no methods).
function W.RefitChoices()
  local gone = nil
  for drop, f in pairs(fitted) do
    if not pcall(refit, drop, f) then gone = gone or {}; gone[#gone + 1] = drop end
  end
  for _, drop in ipairs(gone or {}) do fitted[drop] = nil end
end

-- Re-applies text size and line height to both XP windows and syncs the settings window.
function W.ApplyText()
  if win then
    local line = W.LineStyle()
    for _, id in ipairs(TEXT_IDS) do el[id]:SetStyle(line) end
    el.reset:SetStyle{ fontSize = fontSize() }
    for _, track in ipairs(T.XP.TRACKS) do el[track.key .. "_bar"]:SetStyle{ height = barHeight() } end
  end
  T.Compact.ApplyText()
  T.Daily.ApplyText()
  T.DailyDetail.ApplyText()
  T.Vitals.ApplyText()
  T.Notify.Hud.ApplyText()        -- its own size and spacing, or these when unset
  T.Location.ApplyText()
  T.Combat.ApplyText()            -- Size is a share of the text size
  T.Planner.ApplyText()           -- the shopping list strip
  T.Party.ApplyText()             -- the Party Toolbelt's rows
  T.Aggro.ApplyText()             -- the aggro line and meter
  T.Pet.ApplyText()               -- the pet strip
  W.RefitChoices()
  T.Config.Sync()
end

function W.SavePrefs()
  T.Save("window", prefs)
end

function W.IsShown()
  return win ~= nil and win:IsShown()
end

-- Pinned open by the player (as opposed to popped up by hovering the compact window).
function W.IsOpen()
  return prefs.open == true
end

function W.IsPopup()
  return popup and W.IsShown()
end

-- Pops the window up for the compact window's hover. Does nothing when it is
-- already showing. Quiet on refusal: hover is not worth a chat line.
function W.ShowPopup()
  if not win then build() end
  if win:IsShown() then return false end
  if not win:Show() then return false end
  popup = true
  W.Refresh()
  return true
end

-- Hides the window only if it is a pop-up; a pinned window stays.
function W.HidePopup()
  if popup and win then win:Hide() end
  popup = false
end

function W.Init()
  if win then pcall(function() win:Destroy() end) end   -- started again for another character
  win = nil
  local saved = T.ReadSaved("window")
  prefs = { open = false }
  if type(saved) == "table" then
    prefs.open = saved.open == true
    if type(saved.x) == "number" and type(saved.y) == "number" then prefs.x, prefs.y = saved.x, saved.y end
    if type(saved.font) == "number" and saved.font >= W.FONT_MIN and saved.font <= W.FONT_MAX then
      prefs.font = math.floor(saved.font)
    end
    if type(saved.spacing) == "number" and saved.spacing >= W.SPACING_MIN and saved.spacing <= W.SPACING_MAX then
      prefs.spacing = math.floor(saved.spacing)
    end
    prefs.net = saved.net == true
    if type(saved.look) == "string" and W.LookLabel(saved.look) then prefs.look = saved.look end
  end
  -- Built only when first shown (pinned now, or popped up later): it is ~80 elements, and start-up
  -- builds everything at once against the game's element-creation cap.
  win, el = nil, {}
  if prefs.open then
    build()
    if not win:Show() then T.Print("XP Detailed window could not reopen yet; use /toolbox xpdetailed.") end
  end
  W.Refresh()
end

-- Opens or closes the window and remembers the choice. Returns true when the
-- window ends up in the requested state.
function W.SetOpen(open)
  if not win then build() end
  local ok = true
  if not open then
    win:Hide()
    prefs.open = false
    popup = false
  elseif win:IsShown() or win:Show() then
    prefs.open = true
    popup = false                  -- pinning a popped-up window keeps it open
    W.Refresh()
  else
    -- Show() is refused within 3 s of the player closing it, or more than 5 times in 10 s.
    T.Print("The XP Detailed window can't reopen right now; try again in a few seconds.")
    ok = false
  end
  W.SavePrefs()
  T.Config.Sync()
  return ok
end

function W.Toggle()
  return W.SetOpen(not W.IsOpen())
end

-- Room left of a HUD strip's contents for the drag grip at its top-left corner, which
-- otherwise covers the first number / icon. The docs don't give the grip's size; 14 px is an
-- estimate. Before API 58 add-ons can't tell whether the grip is showing (Lock HUD Positions), so the
-- room is always kept; from API 58 only while the HUD is unlocked (Hud.Grip).
W.GRIP = 14

-- A window's position before the player has moved it (the documented Window defaults).
-- Specs get these rather than nil: the game's Lua passes nil entries on to the UI.
W.DEFAULT_X, W.DEFAULT_Y = 200, 120

-- Moves a HUD frame from settings or chat (its own grip is hidden while the game's "Lock
-- Status Movement" is on). getFrame() returns the frame or nil; home = { x, y } for Reset
-- (or homeFn() returning one, when it depends on the layout).
-- Returns { Get, MoveTo, Nudge, Reset }. The game keeps HUD frames on screen, and
-- SetPosition "remembers the new spot as the player's". `conv` = { toFrame(x), toPlace(x) } (Hud's): positions given
-- and told are the strip's place, not its frame's (they differ while the HUD is locked, API 58).
function W.HudMover(getFrame, home, homeFn, conv)
  local m = {}
  local function finite(n) return type(n) == "number" and n == n and n > -math.huge and n < math.huge end

  -- Left and top as laid out, or nil before the first layout.
  function m.Get()
    local frame = getFrame()
    if not frame then return nil end
    local ok, x, y = pcall(frame.GetPosition, frame)
    if not ok or type(x) ~= "number" or type(y) ~= "number" then return nil end
    x = math.floor(x + 0.5)
    if conv then x = conv.toPlace(x) end
    return x, math.floor(y + 0.5)
  end

  function m.MoveTo(x, y)
    local frame = getFrame()
    if not frame or not finite(x) or not finite(y) then return false end
    x = math.floor(x + 0.5)
    if conv then x = conv.toFrame(x) end
    local ok = pcall(frame.SetPosition, frame, x, math.floor(y + 0.5))
    T.Config.SyncLive()
    return ok
  end

  local function where() return homeFn and homeFn() or home end

  function m.Nudge(dx, dy)
    local x, y = m.Get()
    if not x then x, y = where()[1], where()[2] end
    return m.MoveTo(x + dx, y + dy)
  end

  function m.Reset()
    return m.MoveTo(where()[1], where()[2])
  end

  return m
end

-- Copies a shown window's position into prefs.x/y. Returns true when it moved.
-- Shared with the compact window.
function W.TrackPosition(window, p)
  if not (window and window:IsShown()) then return false end
  local x, y = window:GetPosition()
  if type(x) ~= "number" or type(y) ~= "number" then return false end
  x, y = math.floor(x + 0.5), math.floor(y + 0.5)
  if x == p.x and y == p.y then return false end
  p.x, p.y = x, y
  return true
end

-- Remembers where the player left the window (checked once a second).
function W.Track()
  if W.TrackPosition(win, prefs) then W.SavePrefs() end
end


-- "Next level: 80,000 XP (~1h 06m 40s at 72,000/h)", or why there is no estimate.
function W.NextLevelText(progress, ratePerHour)
  local status, remaining, seconds = T.XP.NextLevel(progress, ratePerHour)
  if status == "eta" then
    return "Next level: " .. T.FormatNumber(remaining) .. " XP (about " .. T.FormatDuration(seconds)
      .. " at " .. rateText(ratePerHour) .. ")"
  elseif status == "norate" then
    local why = (type(ratePerHour) == "number" and ratePerHour < 0) and "losing XP" or "no XP gained yet"
    return "Next level: " .. T.FormatNumber(remaining) .. " XP (" .. why .. ")"
  elseif status == "cap" then
    return "Next level: max level"
  end
  return "Next level: --"
end

-- "Skill levels +3, deaths 1" for the session (pure).
function W.SessionExtra(s)
  local skills, deaths = s.skills or 0, s.deaths or 0
  return "Skill levels +" .. T.FormatNumber(skills) .. ", deaths " .. T.FormatNumber(deaths)
end

-- "Spent 70,000  42,000/h  (pool -20,000, -12,000/h)" for a track (pure but for the pool passed in), or why not;
-- "Spent 800 since 14:05 ..." when it covers only part of the session (review 82).
function W.SpentText(s, key, pool, now)
  local spent, span = T.XP.Spent(s, key, pool, now)
  if not spent then return "Spent: --" end
  local moved = pool - s.pool[key]
  local partial, at = T.XP.SpentPartial(s)
  local since = ""
  if partial then since = at ~= "" and (" since " .. at) or " (part of the session)" end
  return "Spent " .. T.FormatNumber(spent) .. since .. "  " .. rateText(T.XP.PerHour(spent, span))
    .. "  (pool " .. T.XP.Signed(moved) .. ", " .. T.XP.Signed(T.XP.PerHour(moved, span)) .. "/h)"
end

function W.Refresh()
  if not W.IsShown() then return end
  local s = T.session
  if not s then
    T.SetText(el.elapsed, "Waiting for character...")
    return
  end
  local now = T.Now()
  T.SetText(el.elapsed, "Session " .. T.FormatDuration(T.XP.Elapsed(s, now)))
  T.SetText(el.session_extra, W.SessionExtra(s))

  local progress = T.LevelProgress()
  local poolA, poolP = T.ReadPools()
  for _, track in ipairs(T.XP.TRACKS) do
    local k = track.key
    local net = W.GetNet()
    fillChart(s, k, now, net)
    local sessionRate = T.XP.SessionRate(s, k, now, net)
    T.SetText(el[k .. "_gain"], (net and "Net " or "Earned ") .. T.XP.Signed(T.XP.Gained(s, k, net)) .. "  "
      .. rateText(sessionRate)
      .. "  (10m " .. rateText(T.XP.WindowRate(s, k, now, net)) .. ")")
    T.SetText(el[k .. "_spent"], W.SpentText(s, k, k == "a" and poolA or poolP, now))

    local p = progress and progress[track.progress]
    if type(p) == "table" and type(p.level) == "number" then
      local pct = math.max(0, math.min(1, tonumber(p.percent) or 0))
      T.SetText(el[k .. "_head"], string.format("%s  Lv %d  %.1f%%", track.name, math.floor(p.level), pct * 100))
      T.SetValue(el[k .. "_bar"], pct)
      T.SetText(el[k .. "_eta"], W.NextLevelText(p, sessionRate))
    else
      T.SetText(el[k .. "_head"], track.name .. "  Lv --")
      T.SetValue(el[k .. "_bar"], 0)
      T.SetText(el[k .. "_eta"], W.NextLevelText(nil, 0))
    end
  end
end
