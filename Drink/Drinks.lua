-- Pure drink logic: tooltip parsing, picking the least-wasteful drink, downtime
-- tracking between pulls, and stock summaries. No WoW API calls in this file.
local ADDON, ns = ...

local Drinks = {}
ns.Drinks = Drinks

local MAX_GAP = 120      -- seconds; longer gaps (AFK, wipes) don't count as pull downtime
local MIN_GAP = 5        -- seconds; shorter gaps are chain pulls, not a chance to drink
local KEEP_GAPS = 5
local MIN_GAPS = 3
local DEFAULT_SECONDS = 30

-- Tooltip reading, in every client language -----------------------------------------
-- Each language orders the words differently ("Restores 4200 mana over 30 sec", "Stellt im
-- Verlauf von 30 Sek. 4200 Mana wieder her", "30초에 걸쳐 총 4200의 마나"), so no fixed pattern:
-- find the numbers, then tell them apart by what's next to them. A number followed by a time
-- unit is the duration, one followed by % is a percent, and the mana amount is the one nearest
-- the word for mana. Real lines from every language are in tests/locale_tooltips.lua.
-- Keywords are matched on text lowercased with string.lower, which only touches A-Z.

-- Every drink (and food & drink) says you must stay seated; potions and mana gems don't.
-- Only the text before this phrase counts: well-fed bonuses come after it.
local SEATED = {
  "remain seated",          -- enUS (also itIT on Classic, which shows English)
  "앉아 있어야",              -- koKR
  "rester assis", "position assise", -- frFR
  "sitzen",                 -- deDE: "sitzen bleiben", "sitzenbleiben"
  "坐姿",                   -- zhCN, zhTW
  "sentado",                -- esES, esMX, ptBR
  "с места",                -- ruRU: "...если встать с места"
  "sederti",                -- itIT
}
local MANA = { "mana", "maná", "маны", "мана", "마나", "法力" }
-- "...1% of your mana every second over 20 sec": the percent is per second.
local PER_SECOND = {
  "per second", "every second", "초마다", "par seconde", "jede sekunde", "每秒",
  "cada segundo", "por segundo", "раз в сек", "ogni secondo", "al secondo",
}
-- Right after a number, these make it a duration in seconds. A bare "s" only when it stands alone.
local SECONDS = { "^%s*sec", "^%s*sek", "^%s*сек", "^%s*초", "^%s*秒", "^%s*s$", "^%s*s[%s%.,;:]" }
local MIN_DRINK_SECONDS = 10 -- shorter durations are "every 5 sec" bonuses, not drinking

-- Where the first of these words starts in text, and where it ends.
local function findAny(text, words)
  local best, bestEnd
  for _, w in ipairs(words) do
    local s, e = string.find(text, w, 1, true)
    if s and (not best or s < best) then best, bestEnd = s, e end
  end
  return best, bestEnd
end

local function matchesAny(text, patterns)
  for _, p in ipairs(patterns) do
    if string.find(text, p) then return true end
  end
  return false
end

-- The number starting at i: digits, then groups of exactly three after a "," "." or space
-- (thousands, as each language writes them), then an optional 1-2 digit decimal part, dropped.
-- Returns the whole-number value and the index of its last character.
local function readNumber(s, i)
  local _, j = string.find(s, "^%d+", i)
  local digits = string.sub(s, i, j)
  while true do
    local grp = string.match(s, "^[,%. ](%d%d%d)", j + 1)
    if not grp or string.find(s, "^%d", j + 5) then break end
    digits = digits .. grp
    j = j + 4
  end
  local frac = string.match(s, "^[,%.](%d%d?)", j + 1)
  if frac and not string.find(s, "^%d", j + 2 + #frac) then j = j + 1 + #frac end
  return tonumber(digits), j
end

local function normalize(line)
  line = string.gsub(line, "\194\160", " ")         -- no-break space
  line = string.gsub(line, "\226\128\175", " ")     -- narrow no-break space (French)
  line = string.gsub(line, "\226\128\137", " ")     -- thin space
  return string.lower(line)
end

-- One tooltip line (already cut before the "seated" phrase). Returns the parsed drink or nil.
local function parseLine(text)
  local manaAt, manaEnd = findAny(text, MANA)
  if not manaAt then return nil end
  local durations, amounts = {}, {}
  local i = 1
  while true do
    local s = string.find(text, "%d", i)
    if not s then break end
    local value, e = readNumber(text, s)
    local rest = string.sub(text, e + 1)
    if matchesAny(rest, SECONDS) then
      if value ~= 1 then durations[#durations + 1] = { value = value, from = s, to = e } end -- "1초마다" is per second
    else
      local pct = string.find(rest, "^%s*%%") ~= nil
      amounts[#amounts + 1] = { value = value, pct = pct, from = s, to = e }
    end
    i = e + 1
  end
  if #amounts == 0 or #durations == 0 then return nil end

  local function distance(n) -- in bytes, to the near edge of the mana word
    if n.to < manaAt then return manaAt - n.to end
    return n.from - manaEnd
  end
  local amount = amounts[1]
  for _, a in ipairs(amounts) do
    if distance(a) < distance(amount) then amount = a end
  end
  -- The duration nearest the mana word too: "...mana every 5 sec" is a bonus, not 5 s of drinking.
  local duration = durations[1]
  for _, d in ipairs(durations) do
    if distance(d) < distance(duration) then duration = d end
  end
  local seconds = duration.value
  if not seconds or seconds < MIN_DRINK_SECONDS or not amount.value or amount.value <= 0 then return nil end

  local perSecond = findAny(text, PER_SECOND) ~= nil
  if amount.pct then
    return { pct = perSecond and amount.value * seconds or amount.value, seconds = seconds }
  end
  return { mana = perSecond and amount.value * seconds or amount.value, seconds = seconds }
end

-- lines: tooltip text lines. Returns {mana=, seconds=} or {pct=, seconds=}, or nil if not a drink.
function Drinks.ParseTooltip(lines)
  lines = lines or {}
  local texts, seated = {}, false
  for _, line in ipairs(lines) do
    if type(line) == "string" then
      local text = normalize(line)
      local cut = findAny(text, SEATED)
      if cut then
        seated = true
        text = string.sub(text, 1, cut - 1)
      end
      texts[#texts + 1] = text
    end
  end
  if not seated then return nil end
  for _, text in ipairs(texts) do
    local parsed = parseLine(text)
    if parsed then return parsed end
  end
  return nil
end

function Drinks.Resolve(parsed, maxMana)
  if parsed.pct then
    return math.floor((maxMana or 0) * math.min(parsed.pct, 100) / 100), parsed.seconds
  end
  return parsed.mana, parsed.seconds
end

-- label: the game's own "Conjured Item" line in the client's language (ITEM_CONJURED).
function Drinks.IsConjured(name, lines, label)
  if type(name) == "string" and string.find(name, "^Conjured") then return true end
  for _, line in ipairs(lines or {}) do
    if line == "Conjured Item" or (label and line == label) then return true end
  end
  return false
end

-- "name or itemID = mana[, seconds]" per line. Keys: lowercase name or id string.
-- Mana may use thousands commas ("1,200,000"). A comma followed by a space, or by a group that
-- isn't exactly 3 digits, separates the seconds ("4200, 27", "4200,27", "1,200,000, 20").
local function parseValue(v)
  local mana, secs = v, nil
  local head, sep, tail = string.match(v, "^(.*),(%s*)(%d+)$")
  if head and (sep ~= "" or #tail ~= 3) then mana, secs = head, tail end
  mana = string.match(mana, "^%s*(%d[%d,]*)%s*$")
  if not mana then return nil end
  return { mana = tonumber((string.gsub(mana, ",", ""))), seconds = tonumber(secs) or DEFAULT_SECONDS }
end

function Drinks.ParseOverrides(text)
  local out = {}
  for line in string.gmatch((text or "") .. "\n", "([^\n]*)\n") do
    local key, value = string.match(line, "^%s*(.-)%s*=%s*(.-)%s*$")
    local parsed = key and key ~= "" and parseValue(value)
    if parsed then out[string.lower(key)] = parsed end
  end
  return out
end

function Drinks.Effective(drink, downtime)
  if not downtime then return drink.mana end
  return drink.mana * math.min(1, downtime / drink.seconds)
end

-- Is a better than b?  covering: smaller effective wins; otherwise larger effective wins.
-- Ties: smaller total mana, then conjured.
local function better(a, b, covering)
  if a.eff ~= b.eff then
    if covering then return a.eff < b.eff end
    return a.eff > b.eff
  end
  if a.d.mana ~= b.d.mana then return a.d.mana < b.d.mana end
  return a.d.conjured and not b.d.conjured
end

function Drinks.Pick(drinks, deficit, opts)
  opts = opts or {}
  if not deficit or deficit <= 0 or not drinks or #drinks == 0 then return nil end

  local favorite = (opts.favorite or ""):match("^%s*(.-)%s*$"):lower()
  if favorite ~= "" then
    for _, d in ipairs(drinks) do
      if tostring(d.itemID) == favorite or d.name:lower() == favorite then return d, "Favorite" end
    end
  end
  local pool = drinks
  if opts.preferConjured then
    local conj = {}
    for _, d in ipairs(drinks) do if d.conjured then conj[#conj + 1] = d end end
    if #conj > 0 then pool = conj end
  end

  local bestCover, bestAny
  for _, d in ipairs(pool) do
    local c = { d = d, eff = Drinks.Effective(d, opts.downtime) }
    if c.eff >= deficit then
      if not bestCover or better(c, bestCover, true) then bestCover = c end
    end
    if not bestAny or better(c, bestAny, false) then bestAny = c end
  end
  local reason = bestCover and "Smallest full refill" or "Best available recovery"
  if pool ~= drinks then reason = "Prefer mage water" end
  return (bestCover or bestAny).d, reason
end

-- Downtime tracker ----------------------------------------------------------

local Downtime = {}
Downtime.__index = Downtime

function Drinks.NewDowntime()
  return setmetatable({ gaps = {}, lastEnd = nil }, Downtime)
end

function Downtime:RecordEnd(t) self.lastEnd = t end

function Downtime:RecordStart(t)
  if not self.lastEnd then return end
  local gap = t - self.lastEnd
  self.lastEnd = nil
  if gap < MIN_GAP or gap > MAX_GAP then return end
  self.gaps[#self.gaps + 1] = gap
  while #self.gaps > KEEP_GAPS do table.remove(self.gaps, 1) end
end

function Downtime:Reset()
  self.gaps = {}
  self.lastEnd = nil
end

function Downtime:Count() return #self.gaps end

function Downtime:Estimate()
  local n = #self.gaps
  if n < MIN_GAPS then return nil end
  local s = {}
  for i, g in ipairs(self.gaps) do s[i] = g end
  table.sort(s)
  if n % 2 == 1 then return s[(n + 1) / 2] end
  return (s[n / 2] + s[n / 2 + 1]) / 2
end

-- Stock -------------------------------------------------------------------

function Drinks.StockSummary(drinks, maxMana, threshold)
  local total, mana = 0, 0
  local rows = {}
  for _, d in ipairs(drinks or {}) do
    total = total + d.count
    mana = mana + math.min(d.mana, maxMana) * d.count
    rows[#rows + 1] = d
  end
  table.sort(rows, function(a, b)
    if a.count ~= b.count then return a.count > b.count end
    return a.name < b.name
  end)
  local parts = {}
  for i, d in ipairs(rows) do parts[i] = d.name .. " x" .. d.count end
  return {
    total = total,
    refills = maxMana and maxMana > 0 and math.floor(mana / maxMana + 0.5) or 0, -- nearest whole bar
    low = total < threshold,
    breakdown = table.concat(parts, ", "),
  }
end

-- Fill maths ------------------------------------------------------------------
-- How long a drink takes to fill the bar and how many are needed, counting natural regen.

local MAX_DRINKS_SHOWN = 9

local function fillRates(drink, regen)
  regen = regen or 0
  return drink.mana / drink.seconds + regen, drink.mana + regen * drink.seconds
end

-- missing: mana to restore. Returns { seconds, drinks } or nil when nothing is missing.
function Drinks.FillStats(drink, missing, regen)
  local rate, perDrink = fillRates(drink, regen)
  if not missing or missing <= 0 or rate <= 0 or perDrink <= 0 then return nil end
  return { seconds = math.ceil(missing / rate), drinks = math.ceil(missing / perDrink) }
end

-- The same maths as curve points over the mana fraction (0 = empty, 1 = full), for clients
-- where the amount is hidden and only the game can evaluate it:
--   seconds: linear, { {0, secondsForAFullBar}, {1, 0} }
--   drinks:  steps,  { {0, N}, {x, N-1}, ..., {x, 1}, {1, 0} }
function Drinks.FillCurves(drink, maxMana, regen)
  local rate, perDrink = fillRates(drink, regen)
  if not maxMana or maxMana <= 0 or rate <= 0 or perDrink <= 0 then return nil end
  local n = math.min(MAX_DRINKS_SHOWN, math.ceil(maxMana / perDrink))
  local drinks = { { 0, n } }
  for k = n - 1, 1, -1 do
    local x = 1 - k * perDrink / maxMana
    if x > 0 then drinks[#drinks + 1] = { x, k } end
  end
  drinks[#drinks + 1] = { 1, 0 }
  return { seconds = { { 0, math.ceil(maxMana / rate) }, { 1, 0 } }, drinks = drinks }
end
