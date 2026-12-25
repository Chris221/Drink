-- Bag scan + tooltip reading (Compat.ScanDrinks) with stubbed WoW globals.
local NAMES = { "Enum", "UnitPower", "UnitPowerMax", "issecretvalue", "NUM_BAG_SLOTS", "NUM_TOTAL_EQUIPPED_BAG_SLOTS",
  "C_Container", "GetContainerNumSlots", "GetContainerItemID", "GetContainerItemInfo", "C_Item", "GetItemInfo",
  "C_TooltipInfo", "CreateFrame", "WorldFrame", "UnitLevel", "IsUsableItem", "GetItemCooldown",
  "DrinkScanTooltipTextLeft1", "DrinkScanTooltipTextLeft2", "DrinkScanTooltipTextLeft3",
  "GetItemSpell", "ITEM_CONJURED", "UnitBuff", "C_UnitAuras", "GetLocale", "GetItemInfoInstant",
  "ITEM_SPELL_TRIGGER_ONUSE" }

-- A world: items by id = { name, minLevel, lines = {...}, usable = bool, cd = {start, dur} }
-- bags[bag] = { [slot] = { id, count } }
local ITEMS = {
  [1] = { name = "Morning Glory Dew", minLevel = 45, lines = { "Morning Glory Dew", "Use: Restores 2934 mana over 27 sec. Must remain seated while drinking." } },
  [2] = { name = "Conjured Sparkling Water", minLevel = 45, lines = { "Conjured Sparkling Water", "Conjured Item", "Use: Restores 4200 mana over 30 sec. Must remain seated while drinking." } },
  [3] = { name = "Major Mana Potion", minLevel = 49, lines = { "Major Mana Potion", "Use: Restores 1350 to 2250 mana." } },
  [4] = { name = "Star's Tears", minLevel = 65, lines = { "Star's Tears", "Use: Restores 7200 mana over 30 sec. Must remain seated while drinking." } },
  [5] = { name = "Cooldown Water", minLevel = 1, lines = { "Use: Restores 100 mana over 30 sec. Must remain seated while drinking." }, cd = { 10, 30 } },
  [6] = { name = "Retail Water", minLevel = 1, lines = { "Use: Restores 7% of your mana per second for 20 sec Must remain seated while drinking." } },
  [7] = { name = "Weird Juice", minLevel = 1, lines = { "Weird Juice", "Use: Something unparseable." } },
  [8] = { name = "Unusable Water", minLevel = 1, lines = { "Use: Restores 500 mana over 30 sec. Must remain seated while drinking." }, usable = false },
}
local BAGS = {
  [0] = { [1] = { 1, 20 }, [2] = { 3, 5 }, [3] = { 1, 4 } },
  [1] = { [1] = { 2, 14 }, [4] = { 4, 10 } },
  [2] = { [1] = { 5, 3 }, [2] = { 6, 2 }, [3] = { 7, 1 }, [4] = { 8, 6 } },
}

local function world(opts)
  opts = opts or {}
  local tipReads = 0
  local g = {
    UnitPower = function() return 2000 end,
    UnitPowerMax = function() return opts.max or 10000 end,
    UnitLevel = function() return 60 end,
    IsUsableItem = function(id) return ITEMS[id].usable ~= false end,
    GetItemCooldown = function(id) local c = ITEMS[id].cd; if c then return c[1], c[2], 1 end return 0, 0, 1 end,
    GetItemInfo = function(id) local it = ITEMS[id]; if it then return it.name, "link", 1, 1, it.minLevel end end,
    -- classID 0 is Consumable
    GetItemInfoInstant = function(id) local it = ITEMS[id]; if it then return id, "t", "s", "", 1, it.classID or 0, 0 end end,
    ITEM_SPELL_TRIGGER_ONUSE = "Use:",
  }
  local function slots(bag) local n = 0; for s in pairs(BAGS[bag] or {}) do if s > n then n = s end end; return n end
  if opts.legacy then
    g.GetContainerNumSlots = slots
    g.GetContainerItemID = function(bag, slot) local e = BAGS[bag] and BAGS[bag][slot]; return e and e[1] end
    g.GetContainerItemInfo = function(bag, slot) local e = BAGS[bag] and BAGS[bag][slot]; if e then return 100 + e[1], e[2] end end
    -- legacy tooltip scanner
    local tip = { lines = {} }
    function tip:SetOwner() end
    function tip:ClearLines() self.lines = {} end
    function tip:SetItemByID(id)
      tipReads = tipReads + 1
      self.lines = ITEMS[id].lines
      for i = 1, 3 do _G["DrinkScanTooltipTextLeft" .. i] = { GetText = function() return self.lines[i] end } end
    end
    function tip:NumLines() return #self.lines end
    g.CreateFrame = function(kind, name) assert(kind == "GameTooltip" and name == "DrinkScanTooltip"); return tip end
    g.WorldFrame = {}
  else
    g.C_Container = {
      GetContainerNumSlots = slots,
      GetContainerItemInfo = function(bag, slot)
        local e = BAGS[bag] and BAGS[bag][slot]
        if e then return { itemID = e[1], stackCount = e[2], iconFileID = 100 + e[1] } end
      end,
      GetItemCooldown = g.GetItemCooldown,
    }
    g.GetItemCooldown = nil
    g.C_TooltipInfo = { GetItemByID = function(id)
      tipReads = tipReads + 1
      local lines = {}
      for i, t in ipairs(ITEMS[id].lines) do lines[i] = { leftText = t } end
      return { lines = lines }
    end }
  end
  return g, function() return tipReads end
end

local function with_world(g, fn)
  local saved = {}
  for _, n in ipairs(NAMES) do saved[n] = _G[n]; _G[n] = g[n] end
  local ns = {}
  local ok, err = pcall(function()
    load_addon(ns, "Drink/Logic.lua")
    load_addon(ns, "Drink/Drinks.lua")
    load_addon(ns, "Drink/Compat.lua")
    fn(ns.Compat, ns)
  end)
  for _, n in ipairs(NAMES) do _G[n] = saved[n] end
  if not ok then error(err, 0) end
end

local function byName(list)
  local m = {}
  for _, d in ipairs(list) do m[d.name] = d end
  return m
end

local EXPECTED = {
  ["Morning Glory Dew"] = { itemID = 1, name = "Morning Glory Dew", icon = 101, count = 24, mana = 2934, seconds = 27, conjured = false },
  ["Conjured Sparkling Water"] = { itemID = 2, name = "Conjured Sparkling Water", icon = 102, count = 14, mana = 4200, seconds = 30, conjured = true },
  ["Retail Water"] = { itemID = 6, name = "Retail Water", icon = 106, count = 2, mana = 10000, seconds = 20, conjured = false },
}

test("scan: modern API finds usable drinks only", function()
  with_world(world(), function(C)
    eq(byName(C.ScanDrinks({})), EXPECTED)
  end)
end)

test("scan: for stock, drinks on cooldown or not usable right now still count (not level-locked ones)", function()
  -- While I'm drinking, the game reports my drink as on cooldown / not usable: it's still in my bags.
  for _, legacy in ipairs({ false, true }) do
    with_world(world({ legacy = legacy }), function(C)
      local all = byName(C.ScanDrinks({}, true))
      eq(all["Cooldown Water"].count, 3)
      eq(all["Unusable Water"].count, 6)
      eq(all["Morning Glory Dew"].count, 24)
      eq(all["Star's Tears"], nil, "level 65 drink at level 60")
      eq(byName(C.ScanDrinks({}))["Cooldown Water"], nil, "not offered to drink now")
    end)
  end
end)

test("scan: legacy bag + tooltip API gives the same result", function()
  with_world(world({ legacy = true }), function(C)
    eq(byName(C.ScanDrinks({})), EXPECTED)
  end)
end)

test("scan: percent drinks resolve against current max mana", function()
  with_world(world({ max = 1000 }), function(C)
    eq(byName(C.ScanDrinks({}))["Retail Water"].mana, 1000)
  end)
end)

test("scan: overrides win and can add unparseable items", function()
  with_world(world(), function(C, ns)
    local o = ns.Drinks.ParseOverrides("morning glory dew = 3000\n7 = 900, 18")
    local m = byName(C.ScanDrinks(o))
    eq(m["Morning Glory Dew"].mana, 3000)
    eq(m["Morning Glory Dew"].seconds, 30)
    eq(m["Weird Juice"].mana, 900)
    eq(m["Weird Juice"].seconds, 18)
  end)
end)

test("scan: tooltips are read once per item across scans", function()
  local g, reads = world()
  with_world(g, function(C)
    C.ScanDrinks({})
    local first = reads()
    C.ScanDrinks({})
    eq(reads(), first)
  end)
end)

test("scan: a drink whose Use: line hasn't loaded yet isn't remembered as not a drink", function()
  -- Just looted or bought: the item is known but its use text isn't, so the tooltip is only
  -- the name and level line. Seen with Melon Juice on WoW Forever.
  local g = world()
  local loaded = false
  local real = g.C_TooltipInfo.GetItemByID
  g.C_TooltipInfo.GetItemByID = function(id)
    if id == 1 and not loaded then
      return { lines = { { leftText = "Morning Glory Dew" }, { leftText = "Requires Level 45" }, { leftText = "" } } }
    end
    return real(id)
  end
  with_world(g, function(C)
    eq(byName(C.ScanDrinks({}))["Morning Glory Dew"], nil)
    loaded = true
    eq(byName(C.ScanDrinks({}))["Morning Glory Dew"].mana, 2934)
  end)
end)

test("scan: an item that isn't a consumable is read once, Use: line or not", function()
  ITEMS[9] = { name = "Linen Cloth", minLevel = 1, classID = 7, lines = { "Linen Cloth", "Max Stack: 20" } }
  BAGS[3] = { [1] = { 9, 20 } }
  local g, reads = world()
  local ok, err = pcall(with_world, g, function(C)
    C.ScanDrinks({})
    local first = reads()
    C.ScanDrinks({})
    eq(reads(), first)
  end)
  ITEMS[9], BAGS[3] = nil, nil
  if not ok then error(err, 0) end
end)

test("scan: max mana helper", function()
  with_world(world({ max = 1234 }), function(C) eq(C.GetMaxMana(), 1234) end)
  with_world(world({ max = 0 }), function(C) eq(C.GetMaxMana(), nil) end)
end)

test("scan: an item whose tooltip hasn't loaded yet is retried next scan", function()
  local g = world()
  local loaded = false
  local real = g.C_TooltipInfo.GetItemByID
  g.C_TooltipInfo.GetItemByID = function(id)
    if id == 1 and not loaded then return { lines = { { leftText = "Morning Glory Dew" } } } end
    return real(id)
  end
  with_world(g, function(C)
    eq(byName(C.ScanDrinks({}))["Morning Glory Dew"], nil)
    loaded = true
    eq(byName(C.ScanDrinks({}))["Morning Glory Dew"].mana, 2934)
  end)
end)

test("scan: only equipped bags are scanned (MoP Classic bag 5 is a bank bag)", function()
  BAGS[5] = { [1] = { 1, 50 } }
  local ok, err = pcall(function()
    local g = world(); g.NUM_BAG_SLOTS = 4
    with_world(g, function(C) eq(byName(C.ScanDrinks({}))["Morning Glory Dew"].count, 24) end)
    g = world(); g.NUM_TOTAL_EQUIPPED_BAG_SLOTS = 5; g.NUM_BAG_SLOTS = 4
    with_world(g, function(C) eq(byName(C.ScanDrinks({}))["Morning Glory Dew"].count, 74, "retail reagent bag counted") end)
  end)
  BAGS[5] = nil
  if not ok then error(err, 0) end
end)

-- Other languages ------------------------------------------------------------------

test("scan: a German client's conjured water, by the game's own label", function()
  local g = world()
  g.ITEM_CONJURED = "Herbeigezauberter Gegenstand"
  local saved = ITEMS[2]
  ITEMS[2] = { name = "Herbeigezaubertes Sprudelwasser", minLevel = 45, lines = { "Herbeigezaubertes Sprudelwasser",
    "Herbeigezauberter Gegenstand", "Benutzen: Stellt im Verlauf von 30 Sek. 4200 Punkt(e) Mana wieder her. Ihr müsst beim Trinken sitzen bleiben." } }
  local ok, err = pcall(with_world, g, function(C)
    local d = byName(C.ScanDrinks({}))["Herbeigezaubertes Sprudelwasser"]
    eq(d and d.mana, 4200)
    eq(d and d.conjured, true)
  end)
  ITEMS[2] = saved
  if not ok then error(err, 0) end
end)

test("scan: a drink's own spell counts as drinking, by ID or by its name in any language", function()
  local g = world()
  g.GetItemSpell = function(id) if id == 1 then return "Trinken", 430 end end
  local buff
  g.C_UnitAuras = { GetAuraDataByIndex = function(_, i) if i == 1 then return buff end end }
  with_world(g, function(C)
    buff = { name = "Trinken", spellId = 999, expirationTime = 40 }
    eq(C.IsDrinking({}), false, "nothing learned before a scan")
    C.ScanDrinks({})
    eq({ C.IsDrinking({}) }, { true, 40 }, "by localized name")
    buff = { name = "Something else", spellId = 430 }
    eq(C.IsDrinking({}), true, "by spell ID")
    buff = { name = "Getränk", spellId = 1 }
    eq(C.IsDrinking({}), false)
  end)
end)

test("scan: a drink's spell is asked for again until the game knows it, then no more", function()
  local g, reads = world()
  local loaded, asked = false, 0
  g.GetItemSpell = function(id)
    if id ~= 1 then return "Other", 1 end
    asked = asked + 1
    if loaded then return "Trinken", 430 end
  end
  g.C_UnitAuras = { GetAuraDataByIndex = function(_, i) if i == 1 then return { name = "Trinken", spellId = 430 } end end }
  with_world(g, function(C)
    C.ScanDrinks({})
    local first = reads()
    eq(C.IsDrinking({}), false, "the game had no answer yet")
    loaded = true
    C.ScanDrinks({})
    eq(C.IsDrinking({}), true, "learned on the next scan")
    C.ScanDrinks({})
    eq(asked, 2, "not asked again once known")
    eq(reads(), first, "tooltips aren't read again")
  end)
end)

test("scan: legacy UnitBuff spell ID is the 10th return", function()
  local g = world()
  g.GetItemSpell = function(id) if id == 1 then return "Trinken", 430 end end
  g.UnitBuff = function(_, i) if i == 1 then return "x", nil, 0, nil, 30, 77, nil, nil, nil, 430 end end
  with_world(g, function(C)
    C.ScanDrinks({})
    eq({ C.IsDrinking({}) }, { true, 77 })
  end)
end)

test("scan: English clients don't learn drink buffs; the buff names option decides", function()
  local g = world()
  g.GetLocale = function() return "enUS" end
  g.GetItemSpell = function(id) if id == 1 then return "Drink", 430 end end
  g.C_UnitAuras = { GetAuraDataByIndex = function(_, i) if i == 1 then return { name = "Drink", spellId = 430 } end end }
  with_world(g, function(C)
    C.ScanDrinks({})
    eq(C.IsDrinking({}), false, "a buff name removed from the list stays ignored")
  end)
end)
