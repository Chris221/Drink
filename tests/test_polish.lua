local FakeEnv = require("fake_env")
local function load(locale)
  local ns = {}
  local saved = GetLocale
  GetLocale = function() return locale end
  for _, name in ipairs({ "Locale", "Logic", "Drinks", "Tally", "Defaults", "Controller", "Panels", "Options" }) do
    load_addon(ns, "Drink/" .. name .. ".lua")
  end
  GetLocale = saved
  return ns
end

local function setup(o)
  local ns, env = load("enUS"), FakeEnv.New(o)
  local p = deepcopy(ns.defaults.profile)
  local ctrl = ns.Controller.New(p, env)
  ns.ctrl = function() return ctrl end
  ctrl:SyncDrinking()
  return ctrl, env, p, ns
end

local function fight(ctrl, env, start, finish)
  env.mana = start
  ctrl:OnCombatStart()
  env:advance(5)
  env.mana = finish
  ctrl:OnCombatEnd()
  env:advance(0)
end

test("smart: repeated FYIs need a five-point drop, solo low alerts still fire", function()
  local c, e, p = setup({ group = { party = true } })
  p.alert.smart = true
  for _, pct in ipairs({ 95, 93, 90 }) do fight(c, e, 100, pct) end
  eq(e.alerts, { { "fyi", 95 }, { "fyi", 90 } })
  e.group = {}
  fight(c, e, 90, 66)
  fight(c, e, 66, 40)
  fight(c, e, 40, 10)
  eq(e.alerts[3], { "low", 40 })
  eq(e.alerts[4], { "critical", 10 })
  e.hiddenMana = true
  fight(c, e, 50, 10)
  eq(e.hiddenAlerts[1].lowOnly, true)
end)

test("prediction: readable fights only, three samples, zone reset", function()
  local c, e, p = setup()
  p.alert.predict = true
  local hint
  e.showAlert = function(_, _, pulls) hint = pulls end
  fight(c, e, 100, 75)
  fight(c, e, 100, 75)
  eq(hint, nil)
  fight(c, e, 68, 43)
  eq(hint, 1)
  c:OnZoneChanged()
  fight(c, e, 68, 43)
  eq(hint, nil)
end)

test("favorite beats mage water, falls back, and expires before manual drinking", function()
  local mage = { name = "Mage", itemID = 1, mana = 500, conjured = true, seconds = 20, count = 5 }
  local fav = { name = "Dew", itemID = 2, mana = 400, seconds = 10, count = 1 }
  local c, e, p = setup({ drinks = { mage, fav } })
  for _, key in ipairs({ "2", " dew " }) do
    p.recommend.favorite = key
    eq(c:Recommend(), fav)
  end
  e.drinks = { mage }
  eq(c:Recommend(), mage)
  fight(c, e, 90, 40)
  e:advance(11)
  eq(c.lastRec, nil)
  fight(c, e, 90, 40)
  eq(c.lastRec.name, "Mage")
  fight(c, e, 100, 90)
  eq(c.lastRec, nil)
end)

test("stock: vendor and mage switches are independent", function()
  local c, e, p = setup({ mage = "Ada" })
  c:Vendor()
  eq(#e.stocks, 1)
  eq(#e.mageShows, 0)
  p.stock.vendor = false
  c:Vendor()
  eq(#e.stocks, 1)
  p.mage.noConjured = false
  c:OfferMage({ low = false }, {})
  eq(#e.mageShows, 0)
  c:OfferMage({ low = true }, {})
  eq(#e.mageShows, 1)
end)

test("presets: custom restores the original profile after multiple changes", function()
  local _, _, p, ns = setup()
  p.tiers.low.sound = false
  p.announce.channel = "RAID"
  local original = deepcopy(p)
  local presets = ns.BuildOptions(function() return p end).args.alert.args.presets.args
  presets.minimal.func()
  eq(p.tiers.heads.enabled, false)
  eq(p.announce.enabled, false)
  presets.healer.func()
  eq(p.announce.enabled, true)
  eq(p.instanceOnly, true)
  presets.solo.func()
  eq(p.tiers.critical.sound, false)
  presets.custom.func()
  eq(p, original)
end)

test("history: compares new runs to older records and supports the expanded summary", function()
  local c, _, _, ns = setup()
  local rows, gui = {}, {}
  local function noop() end
  function gui:Create()
    return { SetTitle = noop, SetWidth = noop, SetHeight = noop, SetLayout = noop, SetCallback = noop,
      AddChild = noop, SetFullWidth = noop, Hide = noop, SetText = function(_, text) table.insert(rows, text) end }
  end
  local lib, dateFn = LibStub, date
  LibStub = function() return gui end
  date = os.date
  c.store.runs.Mine = {
    { at = 1, drinks = 5, seconds = 45, pulls = 0 },
    { at = 2, drinks = 3, seconds = 30, pulls = 1, remaining = 12, breaks = 2 },
  }
  local ok, err = pcall(function()
    ns.HandleSlash("runs", noop)
    eq(#rows, 5)
    truthy(rows[1]:find("4.0", 1, true))
    truthy(rows[2]:find("(-2)", 1, true))
    truthy(rows[3]:find("15s") and rows[3]:find("Remaining 12"))
    rows = {}
    ns.Panels.History(c.store, "Mine")
    eq(#rows, 3)
  end)
  LibStub, date = lib, dateFn
  if not ok then error(err, 0) end
end)

test("media: built-ins work alone and optional shared sounds and fonts resolve", function()
  local _, _, p, ns = setup()
  local tier = ns.BuildOptions(function() return p end).args.tiers.args.critical.args
  local old = LibStub
  local lib = {}
  function lib:HashTable(kind) return { Demo = kind .. ".file" } end
  function lib:Fetch(kind, key) return self:HashTable(kind)[key] end
  local ok, err = pcall(function()
    LibStub = nil
    eq(tier.cue.values().critical, "Raid warning")
    eq(ns.Media("sound", "lsm:Demo"), nil)
    LibStub = function(name) if name == "LibSharedMedia-3.0" then return lib end end
    eq(tier.cue.values()["lsm:Demo"], "Demo")
    eq(tier.font.values()["lsm:Demo"], "Demo")
    eq(ns.Media("font", "lsm:Demo"), "font.file")
    eq(ns.Media("sound", "lsm:Demo"), "sound.file")
  end)
  LibStub = old
  if not ok then error(err, 0) end
end)

test("locales: every option label and choice has a translation in all supported clients", function()
  for _, locale in ipairs({ "deDE", "frFR", "esES", "esMX", "itIT", "ptBR", "ruRU", "koKR", "zhCN", "zhTW" }) do
    local ns = load(locale)
    local opts = ns.BuildOptions(function() return ns.defaults.profile end)
    local function verify(group)
      for _, opt in pairs(group.args) do
        if type(opt.name) == "string" then truthy(ns.HasTranslation(opt.name), locale .. " " .. opt.name) end
        if type(opt.values) == "table" then
          for _, value in pairs(opt.values) do truthy(ns.HasTranslation(value), locale .. " " .. value) end
        end
        if opt.args then verify(opt) end
      end
    end
    verify(opts)
    ns.TranslateOptions(opts)
    eq(opts.args.drinks.name, ns.L("Drinks"))
    truthy(opts.args.drinks.name ~= "Drinks")
    truthy(ns.defaults.profile.tiers.low.text:find("%m", 1, true))
    truthy(string.format(ns.L("Ask %s for water"), "Ada"):find("Ada"))
  end
end)
