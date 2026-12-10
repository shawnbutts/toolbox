-- Estimated values in Loot Tracker (Toolbox.Prices), and the JSON / URL helpers behind them.
local H = require("harness")

return function(t)
  local ANSWER = '{"generatedAt":"2026-09-28T07:55:19Z","count":1,"items":[{"item":"Iron Ore","lastPrice":5,'
    .. '"lastSoldAt":"2026-07-26T18:56:00Z","avg90d":5,"sold90d":1000}],"missing":["Rusty Nail"]}'

  -- Booted with Loot Tracker open and values on.
  local function withValues()
    H.boot()
    H.chat("/tbx dd")
    H.chat("/tbx dd values on")
  end

  local function row(name)
    for _, r in ipairs(H.detailRows()) do if r[1] == name then return r end end
  end

  local function header() return H.detail():Find("value_summary") end

  t.test("JsonDecode: objects, arrays, strings, numbers, literals", function()
    H.boot()
    local J = Toolbox.JsonDecode
    local v = J('{"a":[1,-2.5,3e2,true,false,null,"x"],"b":{"c":"d"}, "e" : "" }')
    t.eq(v.a[1], 1)
    t.eq(v.a[2], -2.5)
    t.eq(v.a[3], 300)
    t.eq(v.a[4], true)
    t.eq(v.a[5], false)
    t.eq(v.a[6], nil, "null")
    t.eq(v.a[7], "x")
    t.eq(v.b.c, "d")
    t.eq(v.e, "")
    t.eq(J('"a\\"b\\\\c\\/d\\n"'), 'a"b\\c/d\n')
    t.eq(J('"\\u00e9\\u20ac\\ud83d\\ude00"'), "\195\169\226\130\172\240\159\152\128", "UTF-8 from \\u")
    t.eq(#J("[]"), 0)
    t.eq(next(J("{}")), nil)
  end)

  t.test("JsonDecode: bad input gives nil and a reason", function()
    H.boot()
    local J = Toolbox.JsonDecode
    for _, bad in ipairs({ "", "[1,2", '{"a" 1}', '{"a":1} x', '"open', "nope", "{a:1}", '"\\q"' }) do
      local v, err = J(bad)
      t.eq(v, nil, bad)
      t.ok(type(err) == "string", "a reason for " .. bad)
    end
    t.eq(J(nil), nil)
  end)

  t.test("UrlEncode and Format", function()
    H.boot()
    t.eq(Toolbox.UrlEncode("Gold Ore, 5&x=é"), "Gold%20Ore%2C%205%26x%3D%C3%A9")
    local F = Toolbox.Prices.Format
    t.eq(F(1234.4), "1,234g")
    t.eq(F(12), "12g")
    t.eq(F(4.5), "5g", "to the nearest whole gold")
    t.eq(F(4.4), "4g")
    t.eq(F(3), "3g")
    t.eq(F(0.6), "1g")
    t.eq(F(0.2), "<1g", "under half a gold: not 0g")
    t.eq(F(0), "0g")
  end)

  t.test("the values and their summary line in the normal text colour, not dim; whole gold", function()
    withValues()
    H.items({ { "Iron Ore", 3 } })
    H.advance(2)
    H.httpRespond(1, true, 200, '{"items":[{"item":"Iron Ore","avg90d":4.6,"sold90d":10}],"missing":[]}')
    t.eq(header().class, "text", "the summary line")
    t.eq(row("Iron Ore")[3], "14g", "3 x 4.6 = 13.8: to the nearest whole gold")
    local found = false
    local function scan(e)
      if e.kind == "Label" and e.text == "14g" then
        t.eq(e.class, "text", "the value")
        found = true
      end
      for _, c in ipairs(e.children or {}) do scan(c) end
    end
    scan(H.detail())
    t.ok(found, "the value label found")
    t.ok(row("Iron Ore")[4]:find("^About 4.6g each"), "the price each keeps its decimals: " .. row("Iron Ore")[4])
    t.eq(row("Iron Ore")[2], "3 x 4.6g", "in the count too")
  end)

  t.test("a price each: up to 2 decimals, no trailing zeros; totals whole", function()
    H.boot()
    local P = Toolbox.Prices
    t.eq(P.FormatEach(5), "5g")
    t.eq(P.FormatEach(4.5), "4.5g")
    t.eq(P.FormatEach(0.25), "0.25g")
    t.eq(P.FormatEach(2.333), "2.33g")
    t.eq(P.FormatEach(2.996), "3g")
    t.eq(P.FormatEach(1234.567), "1,234.57g")
    t.eq(P.FormatEach(0.004), "<0.01g")
    t.eq(P.Format(13.8), "14g")
  end)

  t.test("off by default: nothing is sent", function()
    H.boot()
    H.chat("/tbx dd")
    H.items({ { "Iron Ore", 40 } })
    H.advance(30)
    t.eq(H.S.requests, nil)
    t.eq(header().visible, false)
    t.eq(row("Iron Ore")[3], "", "no value")
  end)

  t.test("values: looked up, shown per row and in total; unsold items show a dash", function()
    withValues()
    H.items({ { "Iron Ore", 40 }, { "Rusty Nail", 3 } })
    H.advance(2)
    t.eq(#H.S.requests, 1)
    local asked = H.requestedItems(1)
    table.sort(asked)
    t.eq(table.concat(asked, ","), "Iron Ore,Rusty Nail")
    t.ok(header().text:find("looking up prices"), header().text)
    H.httpRespond(1, true, 200, ANSWER)
    t.eq(row("Iron Ore")[3], "200g")
    t.ok(row("Iron Ore")[4]:find("About 5g each: the average of 1,000 sold in the last 90 days; last sold "
      .. "2026%-07%-26"))
    t.eq(row("Rusty Nail")[3], "--", "no sales: a dash, not a gap")
    t.eq(row("Rusty Nail")[4], "No sales on SotANET in the last 90 days")
    t.eq(header().text, "Estimated value 200g (1 of 2 kinds priced, game, SotANET)")
    H.items({ { "Iron Ore", 10 } })
    H.advance(1)
    t.eq(row("Iron Ore")[3], "250g", "follows the count")
    t.eq(#H.S.requests, 1, "no new lookup for a known item")
  end)

  t.test("values: one minimum width for the column, from the longest value; never cut", function()
    withValues()
    H.items({ { "Iron Ore", 40 }, { "Rusty Nail", 3 } })
    H.advance(2)
    t.eq(row("Iron Ore")[3], "...", "while it is looked up")
    H.httpRespond(1, true, 200, ANSWER)
    local labels = {}
    local function scan(e)
      if e.kind == "Label" and (e.text == "200g" or e.text == "--") then labels[#labels + 1] = e end
      for _, c in ipairs(e.children or {}) do scan(c) end
    end
    scan(H.detail())
    t.eq(#labels, 2)
    t.eq(labels[1].style.minWidth, labels[2].style.minWidth, "the same for priced and unpriced rows")
    t.eq(labels[1].style.width, nil, "a minimum, not a fixed width (which cut big values)")
    t.eq(labels[1].style.whiteSpace, "nowrap")
    local small = labels[1].style.minWidth
    H.items({ { "Iron Ore", 60000000 } })                -- 300,000,200g: a long value
    H.advance(1)
    t.ok(labels[1].style.minWidth > small, "wider for a longer value: " .. labels[1].style.minWidth)
    t.ok(labels[1].style.minWidth >= #"300,000,200g" * Toolbox.Window.GetFont() * 0.6, "room for all of it")
    Toolbox.Window.SetFont(18)
    t.ok(labels[1].style.minWidth >= #"300,000,200g" * 18 * 0.6, "follows a text size change")
  end)

  t.test("the price each: in the count (\"40 x 5g\"), on by default, a setting", function()
    withValues()
    H.items({ { "Iron Ore", 40 }, { "Rusty Nail", 3 } })
    H.advance(2)
    H.httpRespond(1, true, 200, ANSWER)
    t.eq(row("Iron Ore")[2], "40 x 5g", "on by default")
    H.chat("/tbx config")
    t.eq(H.config():Find("dd_each").value, true)
    H.change("toolbox_config", "dd_each", false)
    t.eq(row("Iron Ore")[2], "40", "off: the count alone")
    t.eq(H.saved("daily_detail").each, false)
    H.change("toolbox_config", "dd_each", true)
    t.eq(row("Iron Ore")[2], "40 x 5g")
    t.eq(row("Rusty Nail")[2], "3", "no price: the count alone")
    t.eq(row("Iron Ore")[3], "200g", "the total stays in its column")
    t.eq(H.saved("daily_detail").each, true)
    H.clearLogs()
    H.chat("/tbx dd values each off")
    t.ok(H.logged("Price each in the count: off%."), H.lastLog())
    t.eq(row("Iron Ore")[2], "40")
    H.chat("/tbx dd values off")
    t.eq(H.config():Find("dd_each").enabled, false, "greyed out without values")
  end)

  t.test("prices are kept per account across a reload", function()
    withValues()
    H.items({ { "Iron Ore", 40 } })
    H.advance(2)
    H.httpRespond(1, true, 200, ANSWER)
    t.eq(H.saved("prices", "account").items["iron ore"].avg, 5)
    H.advance(Toolbox.flushSeconds)                  -- the day is stored with the flush
    H.reload()                               -- Loot Tracker reopens (it was open)
    H.advance(3)
    t.eq(#H.S.requests, 1, "no new lookup")
    t.eq(row("Iron Ore")[3], "200g", "shown at once from the cache")
  end)

  t.test("a price is kept 3 days after it was fetched, across midnight", function()
    withValues()
    H.S.clock = 1000000
    H.items({ { "Iron Ore", 40 } })
    H.advance(2)
    H.httpRespond(1, true, 200, ANSWER)
    t.eq(H.saved("prices", "account").items["iron ore"].at, 1000000)
    H.S.date = "2026-09-28"                  -- past midnight, but only a few hours later
    H.S.clock = 1000000 + 6 * 3600
    H.reload()
    H.items({ { "Iron Ore", 2 } })
    H.advance(Toolbox.Prices.GAP)
    t.eq(#H.S.requests, 1, "still fresh: no lookup")
    t.eq(row("Iron Ore")[3], "10g", "shown at once from the cache")
    H.S.clock = 1000000 + 2 * 86400
    H.advance(Toolbox.DailyDetail.FULL_EVERY + 3)
    t.eq(#H.S.requests, 1, "two days old: still fresh")
    H.S.clock = 1000000 + 3 * 86400 + 1
    H.advance(Toolbox.DailyDetail.FULL_EVERY + 3)            -- noticed at the next full refresh
    t.eq(#H.S.requests, 2, "3 days old: looked up again")
  end)

  t.test("without a local clock, prices last until midnight", function()
    withValues()
    H.S.noClock = true
    H.items({ { "Iron Ore", 40 } })
    H.advance(2)
    H.httpRespond(1, true, 200, ANSWER)
    t.eq(H.saved("prices", "account").items["iron ore"].at, nil)
    H.advance(5)
    t.eq(#H.S.requests, 1)
    H.S.date = "2026-09-28"
    H.advance(2)                             -- the new day starts
    H.items({ { "Iron Ore", 2 } })
    H.advance(Toolbox.Prices.GAP)
    t.eq(#H.S.requests, 2, "after midnight")
  end)

  t.test("values refresh forgets the cached prices and looks them up again", function()
    withValues()
    H.items({ { "Iron Ore", 40 } })
    H.advance(2)
    H.httpRespond(1, true, 200, ANSWER)
    H.clearLogs()
    H.chat("/tbx dd values refresh")
    t.ok(H.logged("Forgot 1 cached price;"))
    t.eq(next(H.saved("prices", "account").items), nil)
    H.advance(2)
    t.eq(#H.S.requests, 2, "looked up again")
  end)

  t.test("at most 50 names a request, spaced out", function()
    withValues()
    local list = {}
    for i = 1, 60 do list[#list + 1] = { "Item " .. i, 1 } end
    H.items(list)
    H.advance(2)
    t.eq(#H.S.requests, 1)
    t.eq(#H.requestedItems(1), 50)
    H.advance(5)
    t.eq(#H.S.requests, 1, "one at a time")
    H.httpRespond(1, true, 200, '{"items":[],"missing":[]}')
    H.advance(Toolbox.Prices.GAP)
    t.eq(#H.S.requests, 2)
    t.eq(#H.requestedItems(2), 10)
  end)

  t.test("a long URL is split before the client's limit", function()
    H.boot()
    local names = {}
    for i = 1, 50 do names[i] = string.rep("Long Item Name ", 3) .. i end
    local batch, url = Toolbox.Prices.NextBatch(names)
    t.ok(#url <= Toolbox.Prices.URL_MAX, "URL " .. #url)
    t.ok(#batch < 50 and #batch > 10, "split at " .. #batch)
  end)

  t.test("Internet switched off in the add-on manager: the header says so, then it retries", function()
    withValues()
    H.S.httpRefuse = "not_permitted"
    H.items({ { "Iron Ore", 40 } })
    H.advance(3)
    t.eq(H.S.requests, nil)
    t.ok(header().text:find("switch Internet on for Toolbox"), header().text)
    H.S.httpRefuse = nil
    H.advance(Toolbox.Prices.RETRY)
    t.eq(#H.S.requests, 1)
  end)

  t.test("a failed or unanswered lookup is tried again later", function()
    withValues()
    H.items({ { "Iron Ore", 40 } })
    H.advance(2)
    H.httpRespond(1, false, 429, '{"error":"slow down"}', "http_status")
    t.ok(header().text:find("didn't answer"), header().text)
    H.advance(Toolbox.Prices.RETRY + 1)
    t.eq(#H.S.requests, 2, "retried")
    H.advance(Toolbox.Prices.TIMEOUT + 2)    -- never answered (a reload drops requests)
    t.eq(#H.S.requests, 3, "given up and sent again")
    H.httpRespond(3, true, 200, ANSWER)
    t.eq(row("Iron Ore")[3], "200g")
    t.eq(H.httpRespond(2, true, 200, ANSWER), nil, "a late answer to an old request is ignored")
  end)

  t.test("not JSON: treated as a failure", function()
    withValues()
    H.items({ { "Iron Ore", 40 } })
    H.advance(2)
    H.httpRespond(1, true, 200, "<html>oops</html>")
    t.eq(row("Iron Ore")[3], "...", "not priced yet")
    t.ok(header().text:find("didn't answer"))
  end)

  t.test("the '(other items)' bucket is never looked up", function()
    withValues()
    local list = {}
    for i = 1, Toolbox.Daily.MAX_KINDS + 3 do list[#list + 1] = { "K" .. i, 1 } end
    H.items(list)
    H.advance(2)
    for _, name in ipairs(H.requestedItems(1)) do t.ok(name ~= Toolbox.Daily.OTHER) end
  end)

  t.test("a non-English client: SotANET's English names are explained where prices are missing", function()
    H.boot()
    H.S.language = { "German", "de" }
    H.reload()
    H.chat("/tbx dd")
    H.clearLogs()
    H.chat("/tbx dd values on")
    local NOTE = "SotANET lists items by their English names; with the game in German, most items won't be "
      .. "found (--)."
    t.ok(H.logged("^Estimated values: " .. NOTE:gsub("[%(%)%-%.]", "%%%0") .. "$"), "said once, switched on")
    H.items({ { "Eisenerz", 40 } })
    H.advance(2)
    H.httpRespond(1, true, 200, '{"items":[],"missing":["Eisenerz"]}')
    t.eq(row("Eisenerz")[3], "--")
    t.eq(row("Eisenerz")[4], "No sales on SotANET in the last 90 days\n" .. NOTE)
    t.eq(header().text, "Estimated value: none found. SotANET lists English item names; the game is in German")
    H.chat("/tbx config")
    H.change("toolbox_config", "category", "XP & Loot")
    local found = false
    local function walk(el)
      if type(el.text) == "string" and el.text:find(NOTE, 1, true) then found = true end
      for _, c in ipairs(el.children or {}) do walk(c) end
    end
    walk(H.configRaw())
    t.ok(found, "the settings say so too")
    H.advance(Toolbox.Prices.GAP)
    H.clearLogs()
    H.chat("/tbx dd values test")
    H.httpRespond(2, true, 200, ANSWER)
    t.ok(H.logged("connected%. 'Iron Ore': about 5g each.* German, most items won't be found"), "the test too")
  end)

  t.test("an English or unknown language: no note", function()
    for _, lang in ipairs({ { "English", "en" }, { "English (UK)", "en-GB" }, false }) do
      H.boot()
      H.S.language, H.S.noLanguage = lang or nil, lang == false
      H.reload()
      t.eq(Toolbox.Prices.LanguageNote(), nil, tostring(lang and lang[2]))
    end
    H.S.noLanguage = false
  end)

  t.test("values test: one lookup now, even with values off, each step in chat", function()
    H.boot()
    H.clearLogs()
    H.chat("/tbx dd values test")
    t.eq(#H.S.requests, 1)
    t.eq(H.requestedItems(1)[1], "Iron Ore", "the default item")
    t.ok(H.logged("asked SotANET for 'Iron Ore'"))
    H.httpRespond(1, true, 200, ANSWER)
    t.ok(H.logged("connected%. 'Iron Ore': about 5g each %(90%-day average%), 1,000 sold in 90 days, "
      .. "last sold 2026%-07%-26"))
    H.advance(Toolbox.Prices.GAP)
    H.chat("/tbx dd values test Rusty Nail")
    t.eq(H.requestedItems(2)[1], "Rusty Nail", "the name as typed")
    H.httpRespond(2, true, 200, '{"items":[],"missing":["Rusty Nail"]}')
    t.ok(H.logged("'Rusty Nail' has no sales on SotANET in the last 90 days"))
  end)

  t.test("values test: refusals and failures are explained", function()
    H.boot()
    H.S.httpRefuse = "not_permitted"
    H.clearLogs()
    H.chat("/tbx dd values test")
    t.ok(H.logged("refused the request: not_permitted %(switch Internet on for Toolbox in the add%-on manager%)"))
    H.S.httpRefuse = nil
    H.chat("/tbx dd values test")
    H.chat("/tbx dd values test")
    t.ok(H.logged("a lookup is already running"))
    H.httpRespond(1, false, 429, '{"error":"slow down"}', "http_status")
    t.ok(H.logged('failed, http_status %(HTTP 429%): {"error":"slow down"}'))
    H.advance(Toolbox.Prices.GAP)
    H.chat("/tbx dd values test")
    H.advance(Toolbox.Prices.TIMEOUT + 2)
    t.ok(H.logged("no answer after"))
    t.eq(#H.S.requests, 2, "a test that times out isn't sent again")
  end)

  t.test("the settings' Test connection button: one lookup, the result shown under it", function()
    H.boot()
    H.chat("/tbx config")
    H.S.httpRefuse = "not_permitted"
    H.click("toolbox_config", "dd_values_test")
    t.ok(H.config():Find("dd_values_msg").text:find("^the game refused the request: not_permitted"))
    H.S.httpRefuse = nil
    H.advance(Toolbox.Prices.GAP)
    H.click("toolbox_config", "dd_values_test")
    t.eq(H.requestedItems(#H.S.requests)[1], "Iron Ore")
    t.eq(H.config():Find("dd_values_msg").text, "asked SotANET for 'Iron Ore'...")
    H.httpRespond(#H.S.requests, true, 200, ANSWER)
    t.ok(H.config():Find("dd_values_msg").text:find("^connected%. 'Iron Ore': about 5g each"))
    t.ok(H.logged("Price test: connected"), "in chat too")
  end)

  t.test("the setting and the command follow each other; off hides the column", function()
    H.boot()
    H.chat("/tbx dd")
    H.chat("/tbx config")
    t.eq(H.config():Find("dd_values").value, false)
    H.change("toolbox_config", "dd_values", true)
    t.eq(H.saved("daily_detail").values, true)
    H.items({ { "Iron Ore", 40 } })
    H.advance(2)
    H.httpRespond(1, true, 200, ANSWER)
    t.eq(row("Iron Ore")[3], "200g")
    H.chat("/tbx dd values off")
    t.eq(H.config():Find("dd_values").value, false)
    t.eq(H.detail():Find("list").children[1].children[3].visible, false)
    t.eq(header().visible, false)
  end)
  t.test("quest items (API 52's isQuest) aren't looked up; their row says so; out of the kinds", function()
    withValues()
    H.items({ { "Iron Ore", 40 }, { "Sealed Letter", 1, { isQuest = true } },
              { "Rusty Nail", 3, { isQuest = false } } })
    H.advance(2)
    local asked = H.requestedItems(1)
    table.sort(asked)
    t.eq(table.concat(asked, ","), "Iron Ore,Rusty Nail", "the quest item isn't sent")
    H.httpRespond(1, true, 200, ANSWER)
    t.eq(row("Sealed Letter")[3], "quest")
    t.ok(row("Sealed Letter")[4]:find("^A quest item"), row("Sealed Letter")[4])
    t.eq(header().text, "Estimated value 200g (1 of 2 kinds priced, game, SotANET)", "the quest item isn't a kind")
    H.reload()                                           -- the Loot Tracker stays open
    H.items({ { "Sealed Letter", 1 } })
    H.advance(Toolbox.Prices.GAP + 2)
    t.eq(#H.S.requests, 1, "remembered across a reload, even from a gain without the flag")
    t.eq(row("Sealed Letter")[3], "quest")
    H.chat("/tbx dd values refresh")
    t.eq(Toolbox.Prices.IsQuest("Sealed Letter"), true, "a refresh forgets prices, not quest marks")
    H.items({ { "Sealed Letter", 1, { isQuest = false } } })
    H.advance(Toolbox.Prices.GAP + 2)
    local again = H.requestedItems(#H.S.requests)
    local found = false
    for _, n in ipairs(again) do if n == "Sealed Letter" then found = true end end
    t.ok(found, "a gain that says it isn't a quest item looks it up")
  end)

  t.test("quest items from a game-object item list (review 85)", function()
    withValues()
    H.S.itemObjects = true
    H.items({ { "Iron Ore", 40 }, { "Sealed Letter", 1, { isQuest = true } } })
    H.S.itemObjects = nil
    t.eq(Toolbox.Prices.IsQuest("Sealed Letter"), true)
    H.advance(2)
    t.ok(row("Iron Ore") and row("Iron Ore")[2]:find("40"), "counted too")
    t.eq(table.concat(H.requestedItems(1), ","), "Iron Ore", "the quest item isn't sent")
  end)

  t.test("a name marked a quest item while queued or in flight isn't sent or priced", function()
    withValues()
    H.items({ { "Iron Ore", 1 } })
    H.advance(2)
    H.items({ { "Sealed Letter", 1 } })                     -- queued behind the request in flight
    H.items({ { "Sealed Letter", 1, { isQuest = true } } })
    H.advance(Toolbox.Prices.GAP + 2)
    t.eq(#H.S.requests, 1, "dropped from the queue")
    H.items({ { "Iron Ore", 1, { isQuest = true } } })       -- the one in flight
    H.httpRespond(1, true, 200, ANSWER)
    t.eq(Toolbox.Prices.Average("Iron Ore"), nil, "the answer doesn't overwrite the mark")
    t.eq(row("Iron Ore")[3], "quest")
  end)

  t.test("the item card's prices (API 63): taken from the bags before SotANET; the rest asked there", function()
    H.apiVersion = 63
    local ok, err = pcall(function()
      withValues()
      H.S.inventory = {
        { name = "Iron Ore", quantity = 40, playersLow = 4, playersHigh = 6, playersSales = 120 },
        { name = "Rusty Nail", quantity = 3 },                        -- not traded lately: no players' price
        { name = "Picked Flower", quantity = 1, noValue = true, playersLow = 1, playersHigh = 1, playersSales = 3 },
      }
      H.items({ { "Iron Ore", 40 }, { "Rusty Nail", 3 }, { "Picked Flower", 1 } })
      H.advance(2)
      local asked = H.requestedItems(1)
      table.sort(asked)
      t.eq(table.concat(asked, ","), "Picked Flower,Rusty Nail", "Iron Ore has the game's price")
      t.eq(row("Iron Ore")[3], "200g", "40 x 5 (the middle of 4 and 6)")
      t.ok(row("Iron Ore")[4]:find("^About 5g each: what players paid in the last month %(the game's item card,"
        .. " 120 sales%)$"), row("Iron Ore")[4])
      t.ok(header().text:find("kinds priced, game, SotANET%)$"), header().text)
      H.reload()
      t.eq(Toolbox.Prices.Average("Iron Ore"), 5, "kept")
    end)
    H.apiVersion = nil
    if not ok then error(err, 0) end
  end)

  t.test("the item card's prices (API 63): the bags read once a new name, not again while SotANET is refused",
    function()
    H.apiVersion = 63
    local ok, err = pcall(function()
      withValues()
      H.S.httpRefuse = "disabled"
      H.S.inventory = { { name = "Iron Ore", quantity = 40, playersLow = 4, playersHigh = 6, playersSales = 120 },
                        { name = "Rusty Nail", quantity = 3 } }
      H.items({ { "Rusty Nail", 3 } })
      H.advance(2)
      local reads = H.S.inventoryReads or 0
      H.advance(10 * Toolbox.Prices.CARD_EVERY)
      t.eq((H.S.inventoryReads or 0) - reads, 0, "no more reads for a name the card doesn't price")
      H.items({ { "Iron Ore", 40 } })
      H.advance(Toolbox.Prices.CARD_EVERY + 1)
      t.eq((H.S.inventoryReads or 0) - reads, 1, "a new name: read once")
      t.eq(row("Iron Ore")[3], "200g")
    end)
    H.apiVersion = nil
    if not ok then error(err, 0) end
  end)

  t.test("the item card's prices (API 63): names wait a while for the game's price list after login", function()
    H.apiVersion = 63
    local ok, err = pcall(function()
      withValues()
      H.S.inventory = { { name = "Iron Ore", quantity = 40 } }        -- the list not fetched yet: no row has sales
      H.items({ { "Iron Ore", 40 } })
      H.advance(2)
      t.eq(#(H.S.requests or {}), 0, "waiting for the game's list")
      H.S.inventory[1].playersLow, H.S.inventory[1].playersHigh, H.S.inventory[1].playersSales = 5, 5, 9
      H.advance(Toolbox.Prices.CARD_EVERY + 1)
      t.eq(row("Iron Ore")[3], "200g")
      t.eq(#(H.S.requests or {}), 0, "never asked SotANET")
      H.S.inventory = { { name = "Rusty Nail", quantity = 1 } }
      H.items({ { "Rusty Nail", 1 } })
      H.advance(Toolbox.Prices.CARD_WAIT + Toolbox.Prices.CARD_EVERY + 2)
      t.eq(H.requestedItems(1)[1], "Rusty Nail", "after the wait SotANET is asked")
    end)
    H.apiVersion = nil
    if not ok then error(err, 0) end
  end)
end
