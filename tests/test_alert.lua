-- Smoke test for the UI module with stub WoW frames: exercises every code path for nil/typo errors.
local function stubObject(log)
  local o = { shown = false, scripts = {}, alpha = 1, scale = 1 }
  local methods = {
    Show = function(self) self.shown = true end,
    Hide = function(self) self.shown = false end,
    IsShown = function(self) return self.shown end,
    SetScript = function(self, k, f) self.scripts[k] = f end,
    SetAlpha = function(self, a) self.alpha = a end,
    SetText = function(self, t) self.text = t; log[#log + 1] = t end,
    SetFormattedText = function(self, fmt, ...) self.text = string.format(fmt, ...); log[#log + 1] = self.text end,
    GetPoint = function() return "TOP", nil, "TOP", 5, -40 end,
    SetPoint = function(self, ...) self.point = { ... } end,
    SetValue = function(self, v) self.value = v end,
    SetScale = function(self, s) self.scale = s end,
    GetScale = function(self) return self.scale end,
    CreateTexture = function() return stubObject(log) end,
    CreateFontString = function() return stubObject(log) end,
  }
  -- Real WoW widget methods Alert.lua may call; anything else capitalized is a typo.
  local NOOP = { "SetMinMaxValues", "SetStatusBarTexture", "SetStatusBarColor", "SetSize", "SetFrameStrata", "SetClampedToScreen", "SetMovable", "RegisterForDrag",
    "StartMoving", "StopMovingOrSizing", "ClearAllPoints", "EnableMouse", "SetAllPoints",
    "SetColorTexture", "SetTexture", "SetBlendMode", "SetFont", "SetTextColor" }
  for _, m in ipairs(NOOP) do methods[m] = methods[m] or function() end end
  return setmetatable(o, { __index = function(_, k)
    if methods[k] then return methods[k] end
    if type(k) == "string" and k:match("^%u") then error("unknown WoW widget method: " .. k, 2) end
    return nil
  end })
end

local G = { "DrinkAlertFrame", "CreateFrame", "UIParent", "STANDARD_TEXT_FONT", "SOUNDKIT", "PlaySound" }

test("progress: updates, chimes once, handles hidden mana, previews locally and yields to pulls", function()
  local saved, frames, log, sounds = {}, {}, {}, 0
  for _, name in ipairs(G) do saved[name] = _G[name] end
  CreateFrame = function(_, name)
    local f = stubObject(log)
    if name then frames[name] = f else frames.preview = f end
    return f
  end
  PlaySound = function() sounds = sounds + 1 end
  UIParent, STANDARD_TEXT_FONT = stubObject(log), "font"
  local ok, err = pcall(function()
    local ns = {}
    for _, name in ipairs({ "Locale", "Defaults", "Drinks", "Alert", "Panels" }) do
      load_addon(ns, "Drink/" .. name .. ".lua")
    end
    local p = deepcopy(ns.defaults.profile)
    p.alert.readySound = true
    local env = require("fake_env").New({ mana = 60 })
    local c = { p = p, env = env, drinking = true, Recommend = function() end }
    ns.ctrl = function() return c end
    ns.Compat = { GetMaxMana = env.getMaxMana, GetManaPercent = env.getManaPct, ManaHidden = env.manaHidden,
      HiddenManaView = function() return { hasPercent = true, percent = 47 } end }
    ns.Alert.Init(p)
    DrinkAlertFrame = frames.DrinkAlertFrame
    ns.Panels.Start({ name = "Dew", mana = 500, seconds = 10 }, 0)
    local bar = frames.DrinkProgress
    eq(bar.value, 60)
    truthy(bar.detail.text:find("~4s") and bar.detail.text:find("~8s"))
    for _, pct in ipairs({ 80, 78, 90 }) do
      env.mana = pct
      bar.scripts.OnUpdate(bar, 0.25)
    end
    eq(sounds, 1)
    env.hiddenMana = true
    bar.scripts.OnUpdate(bar, 0.25)
    eq(bar.percent.text, "47%")
    eq(bar.detail.text, "")
    ns.Alert.ShowPull()
    eq(bar.shown, false)
    eq(bar.scripts.OnUpdate, nil)
    c.drinking = false
    ns.Panels.Preview()
    frames.preview.scripts.OnUpdate(frames.preview, 2)
    eq(bar.value, 25)
    bar.scripts.OnUpdate(bar, 5)
    eq(bar.value, 100)
    bar.scripts.OnUpdate(bar, 1)
    eq(ns.Panels.Busy(), false)
    eq(#env.sent, 0)
  end)
  for _, name in ipairs(G) do _G[name] = saved[name] end
  if not ok then error(err, 0) end
end)

test("alert: show, fade, lock and drag paths run without errors", function()
  local saved = {}
  for _, n in ipairs(G) do saved[n] = _G[n] end
  local log, frames, sounds = {}, {}, {}
  _G.CreateFrame = function(_, name) local f = stubObject(log); if name then frames[name] = f end; return f end
  _G.UIParent = stubObject(log)
  _G.STANDARD_TEXT_FONT = "font"
  _G.SOUNDKIT = { RAID_WARNING = 8959 }
  _G.PlaySound = function(id) sounds[#sounds + 1] = id end

  local ok, err = pcall(function()
    local ns = {}
    load_addon(ns, "Drink/Defaults.lua")
    load_addon(ns, "Drink/Alert.lua")
    local profile = deepcopy(ns.defaults.profile)
    local A = ns.Alert
    A.Init(profile)
    local f, flash = frames.DrinkAlertFrame, frames.DrinkAlertFlash
    truthy(f and flash, "frames created")
    eq(f.shown, false, "locked + idle = hidden")

    A.Show("critical", 12)
    eq(f.shown, true); eq(flash.shown, true)
    truthy(log[#log]:find("12%% mana"), "critical text: " .. tostring(log[#log]))
    eq(sounds, { 8959 })
    A.ShowStock({ total = 3, low = true, refills = 2 })
    truthy(log[#log]:find("12%% mana"), "stock must not replace critical")
    f.scripts.OnUpdate(f, 3)            -- mid-pulse
    eq(f.shown, true)
    f.scripts.OnUpdate(f, 3.5)          -- past 6s duration
    eq(f.shown, false); eq(flash.shown, false)

    A.Show("fyi", 90)
    eq(flash.shown, false, "no flash for fyi")
    eq(#sounds, 1, "fyi is silent")
    A.Hide()
    eq(f.shown, false)

    A.Show("unknown", nil)
    truthy(log[#log]:find("unknown"), "unknown text")
    A.Show("heads", 65); A.Show("low", 35)
    eq(#sounds, 4, "heads, low and unknown play sounds (fallback ids)")

    A.SetLocked(false)
    eq(profile.alert.locked, false)
    eq(f.shown, true, "drag handle visible")
    f.scripts.OnDragStart(f); f.scripts.OnDragStop(f)
    eq(profile.alert.point, { "TOP", "TOP", 5, -40 })
    A.Show("low", 35)
    A.Hide()
    eq(f.shown, true, "unlocked hide returns to drag handle")
    truthy(log[#log]:find("Drag me"), "drag text restored")

    A.SetLocked(true)
    eq(f.shown, false)
    local n = #sounds
    profile.tiers.low.sound = false
    A.Show("low", 35)
    eq(#sounds, n, "low tier sound toggled off")
    profile.tiers.low.sound = true
    A.Show("low", 35)
    eq(#sounds, n + 1, "low tier sound back on")
    profile.alert.intensity = 0.35
    A.Show("critical", 9)
    eq(flash.alpha, 0.35)
    profile.alert.compact = true
    A.Show("low", 25)
    truthy(log[#log]:match("^|T"), "compact icon")
    profile.alert.scale = 1.5
    A.ApplyLayout()
  end)
  for _, n in ipairs(G) do _G[n] = saved[n] end
  if not ok then error(err, 0) end
end)

test("alert: changing scale keeps the dragged position on screen", function()
  local saved = {}
  for _, n in ipairs(G) do saved[n] = _G[n] end
  local log, frames = {}, {}
  _G.CreateFrame = function(_, name) local f = stubObject(log); if name then frames[name] = f end; return f end
  _G.UIParent = stubObject(log)
  _G.STANDARD_TEXT_FONT = "font"
  _G.SOUNDKIT = {}
  _G.PlaySound = function() end
  local ok, err = pcall(function()
    local ns = {}
    load_addon(ns, "Drink/Defaults.lua")
    load_addon(ns, "Drink/Alert.lua")
    local profile = deepcopy(ns.defaults.profile)
    profile.alert.scale = 2
    ns.Alert.Init(profile)
    local f = frames.DrinkAlertFrame
    f.scripts.OnDragStop(f)                       -- GetPoint reports 5, -40 in frame (x2) units
    eq(profile.alert.point, { "TOP", "TOP", 10, -80 }, "saved in screen units")
    ns.Alert.ApplyLayout()
    eq({ f.point[1], f.point[3], f.point[4], f.point[5] }, { "TOP", "TOP", 5, -40 })
    profile.alert.scale = 1
    ns.Alert.ApplyLayout()
    eq({ f.point[4], f.point[5] }, { 10, -80 }, "same screen position at scale 1")
  end)
  for _, n in ipairs(G) do _G[n] = saved[n] end
  if not ok then error(err, 0) end
end)

test("alert: stock line, good vs low, silent", function()
  local saved = {}
  for _, n in ipairs(G) do saved[n] = _G[n] end
  local log, frames, sounds = {}, {}, {}
  _G.CreateFrame = function(_, name) local f = stubObject(log); if name then frames[name] = f end; return f end
  _G.UIParent = stubObject(log)
  _G.STANDARD_TEXT_FONT = "font"
  _G.SOUNDKIT = {}
  _G.PlaySound = function(id) sounds[#sounds + 1] = id end
  local ok, err = pcall(function()
    local ns = {}
    load_addon(ns, "Drink/Defaults.lua")
    load_addon(ns, "Drink/Alert.lua")
    local profile = deepcopy(ns.defaults.profile)
    ns.Alert.Init(profile)
    local f, flash = frames.DrinkAlertFrame, frames.DrinkAlertFlash
    ns.Alert.ShowStock({ total = 34, refills = 21, low = false })
    eq(log[#log], "Drinks: 34 (~21 refills) - you're good")
    eq(f.shown, true); eq(flash.shown, false); eq(#sounds, 0)
    -- In a dungeon I've run before: what it's likely to take, in place of the refills.
    ns.Alert.ShowStock({ total = 8, refills = 3, low = true, need = 14 })
    eq(log[#log], "Drinks: 8 (~14 needed) - STOCK UP")
    ns.Alert.ShowStock({ total = 16, refills = 9, low = false, need = 14 })
    eq(log[#log], "Drinks: 16 (~14 needed) - you're good")
    ns.Alert.ShowStock({ total = 6, refills = 3, low = true })
    eq(log[#log], "Drinks: 6 (~3 refills) - STOCK UP")
    ns.Alert.ShowStock({ total = 1, refills = 1, low = true })
    eq(log[#log], "Drinks: 1 (~1 refill) - STOCK UP")
    ns.Alert.ShowStock({ total = 1, refills = 0, low = true })
    eq(log[#log], "Drinks: 1 (<1 refill) - STOCK UP", "some drink, under half a bar")
    ns.Alert.ShowStock({ total = 0, refills = 0, low = true })
    eq(log[#log], "Drinks: 0 - STOCK UP", "nothing to count")
    f.scripts.OnUpdate(f, 6.1)
    eq(f.shown, false, "gone after 6s")
  end)
  for _, n in ipairs(G) do _G[n] = saved[n] end
  if not ok then error(err, 0) end
end)

test("alert: hidden mana - the game picks the tier, the % is drawn, 4s, sound only if confirmed low", function()
  local saved = {}
  for _, n in ipairs(G) do saved[n] = _G[n] end
  local log, frames, sounds = {}, {}, {}
  _G.CreateFrame = function(_, name) local f = stubObject(log); if name then frames[name] = f end; return f end
  _G.UIParent = stubObject(log)
  _G.STANDARD_TEXT_FONT = "font"
  _G.SOUNDKIT = { RAID_WARNING = 8959 }
  _G.PlaySound = function(id) sounds[#sounds + 1] = id end
  local ok, err = pcall(function()
    local ns = {}
    load_addon(ns, "Drink/Defaults.lua")
    load_addon(ns, "Drink/Alert.lua")
    local profile = deepcopy(ns.defaults.profile)
    ns.Alert.Init(profile)
    local f, flash, layer = frames.DrinkAlertFrame, frames.DrinkAlertFlash, frames.DrinkAlertHidden
    truthy(layer and layer.texts, "hidden layer with a text per tier")

    -- has/hasPercent are plain booleans; alpha/percent may be secrets the addon must never test.
    local ALL = { critical = true, low = true, heads = true, fyi = true }
    ns.Alert.ShowHidden({ percent = 12, hasPercent = true, alpha = { critical = 1, low = 0, heads = 0, fyi = 0 }, has = ALL }, false)
    eq(f.shown, true); eq(layer.shown, true)
    eq(layer.texts.critical.text, "DRINK!  12% mana")
    eq(layer.texts.critical.alpha, 1); eq(layer.texts.fyi.alpha, 0)
    eq(flash.shown, true, "critical flash on; the game decides via the texture alpha")
    eq(flash.tex.alpha, 1)
    eq(#sounds, 0, "no confirmed low mana: silent")
    f.scripts.OnUpdate(f, 3.9); eq(f.shown, true)
    f.scripts.OnUpdate(f, 0.2); eq(f.shown, false, "4s")

    ns.Alert.ShowHidden({ percent = 9, hasPercent = true, alpha = { critical = 1 }, has = { critical = true } }, true)
    eq(sounds, { 8959 }, "confirmed low: critical sound")
    eq(layer.texts.heads.alpha, 0, "a tier missing from the view stays invisible")

    ns.Alert.Show("low", 30)
    eq(layer.shown, false, "normal alert hides the hidden layer")
    profile.tiers.critical.flash = false
    ns.Alert.ShowHidden({ percent = 9, hasPercent = true, alpha = { critical = 1 }, has = { critical = true } }, false)
    eq(flash.shown, false)
    profile.tiers.critical.flash = true

    -- The game refused a curve: decide from the flags only, never from the value itself.
    ns.Alert.ShowHidden({ percent = "?", hasPercent = false, alpha = { critical = "?" }, has = {} }, false)
    eq(layer.texts.critical.alpha, 0, "no flag: invisible")
    eq(flash.shown, false, "no flag: no flash")
    eq(layer.texts.critical.text, "DRINK!", "no percent flag: plain text")
  end)
  for _, n in ipairs(G) do _G[n] = saved[n] end
  if not ok then error(err, 0) end
end)

test("alert: pull warning and the ask-a-mage button", function()
  local saved = {}
  for _, n in ipairs(G) do saved[n] = _G[n] end
  local log, frames, sounds = {}, {}, {}
  _G.CreateFrame = function(_, name) local f = stubObject(log); if name then frames[name] = f end; return f end
  _G.UIParent = stubObject(log)
  _G.STANDARD_TEXT_FONT = "font"
  _G.SOUNDKIT = { RAID_WARNING = 8959 }
  _G.PlaySound = function(id) sounds[#sounds + 1] = id end
  local ok, err = pcall(function()
    local ns = {}
    load_addon(ns, "Drink/Defaults.lua")
    load_addon(ns, "Drink/Alert.lua")
    local profile = deepcopy(ns.defaults.profile)
    ns.Alert.Init(profile)
    local f, flash, mage = frames.DrinkAlertFrame, frames.DrinkAlertFlash, frames.DrinkMageButton
    truthy(mage, "mage button created")
    eq(mage.shown, false)

    ns.Alert.ShowPull()
    eq(log[#log], "PULL - stand up!")
    eq(f.shown, true); eq(flash.shown, false)
    eq(sounds, { 8959 })
    ns.Alert.ShowStock({ total = 3, low = true, refills = 2 })
    eq(log[#log], "PULL - stand up!", "stock must not replace pull")
    f.scripts.OnUpdate(f, 3.1)
    eq(f.shown, false, "3s")
    profile.tiers.critical.sound = false
    ns.Alert.ShowPull()
    eq(#sounds, 1, "respects the critical sound toggle")

    local asked = 0
    ns.ctrl = function() return { RequestWater = function() asked = asked + 1 end } end
    ns.Alert.ShowMage("Jaina")
    eq(mage.shown, true)
    eq(mage.label.text, "Ask Jaina for water")
    eq(asked, 0, "showing sends nothing")
    mage.scripts.OnClick(mage)
    eq(asked, 1)
    ns.Alert.HideMage()
    eq(mage.shown, false)
  end)
  for _, n in ipairs(G) do _G[n] = saved[n] end
  if not ok then error(err, 0) end
end)

test("alert: the game's Edit Mode unlocks while it's open and locks again when it closes", function()
  local saved = {}
  for _, n in ipairs(G) do saved[n] = _G[n] end
  local log, frames = {}, {}
  _G.CreateFrame = function(_, name) local f = stubObject(log); if name then frames[name] = f end; return f end
  _G.UIParent = stubObject(log)
  _G.STANDARD_TEXT_FONT = "font"
  _G.SOUNDKIT = { RAID_WARNING = 8959 }
  _G.PlaySound = function() end
  local ok, err = pcall(function()
    local ns = {}
    load_addon(ns, "Drink/Defaults.lua")
    load_addon(ns, "Drink/Alert.lua")
    local profile = deepcopy(ns.defaults.profile)
    local A = ns.Alert
    local buttonLocks = {}
    ns.DrinkButton = { SetLocked = function(v) buttonLocks[#buttonLocks + 1] = v end }
    A.Init(profile)
    buttonLocks = {} -- Init applies the saved lock state; only what Edit Mode does matters here
    local f = frames.DrinkAlertFrame

    A.EditMode(true)
    eq(profile.alert.locked, true, "a temporary unlock is never saved")
    eq(f.shown, true, "drag handle up")
    truthy(log[#log]:find("Drink alert"), "handle says what it is: " .. tostring(log[#log]))
    eq(buttonLocks, { false }, "the drink button unlocks with it")
    A.Show("low", 35); A.Hide()
    truthy(log[#log]:find("Drink alert"), "handle text comes back after an alert")
    A.EditMode(false)
    eq(profile.alert.locked, true)
    eq(f.shown, false)
    eq(buttonLocks[#buttonLocks], true, "the drink button locks with it")

    -- Unlocked by hand beforehand: Edit Mode leaves it that way when it closes.
    A.SetLocked(false)
    truthy(log[#log]:find("/drink lock"), "the usual handle text outside Edit Mode")
    A.EditMode(true); A.EditMode(false)
    eq(profile.alert.locked, false, "my own unlock survives Edit Mode")

    -- Closing without ever opening does nothing.
    A.SetLocked(true)
    A.EditMode(false)
    eq(profile.alert.locked, true)

    -- /drink lock and /drink unlock while it's open win over Edit Mode, and are saved.
    A.EditMode(true)
    A.SetLocked(true)
    eq(f.shown, false, "locked right away")
    A.EditMode(false); A.EditMode(true)
    A.SetLocked(false)
    A.EditMode(false)
    eq(profile.alert.locked, false)
    eq(f.shown, true, "an unlock made by hand outlives Edit Mode")
    A.SetLocked(true)

    -- Switching profiles while it's open: both profiles keep their own saved lock.
    local other = deepcopy(ns.defaults.profile)
    A.EditMode(true)
    A.Init(other)
    eq(f.shown, true, "still unlocked for Edit Mode")
    eq(A.IsLocked(), false)
    A.EditMode(false)
    eq({ profile.alert.locked, other.alert.locked }, { true, true })
    eq(f.shown, false)
  end)
  for _, n in ipairs(G) do _G[n] = saved[n] end
  if not ok then error(err, 0) end
end)

test("alert: per-tier text, %m is the mana %, gentle FYI default, works with hidden mana", function()
  local saved = {}
  for _, n in ipairs(G) do saved[n] = _G[n] end
  local log, frames = {}, {}
  _G.CreateFrame = function(_, name) local f = stubObject(log); if name then frames[name] = f end; return f end
  _G.UIParent = stubObject(log)
  _G.STANDARD_TEXT_FONT = "font"
  _G.SOUNDKIT = { RAID_WARNING = 8959 }
  _G.PlaySound = function() end
  local ok, err = pcall(function()
    local ns = {}
    load_addon(ns, "Drink/Defaults.lua")
    load_addon(ns, "Drink/Alert.lua")
    local profile = deepcopy(ns.defaults.profile)
    local A = ns.Alert
    A.Init(profile)
    local layer = frames.DrinkAlertHidden

    A.Show("fyi", 89);      eq(log[#log], "Top up?  89% mana")
    A.Show("heads", 65);    eq(log[#log], "Drink soon  65% mana")
    A.Show("low", 35);      eq(log[#log], "DRINK!  35% mana")
    A.Show("critical", 12); eq(log[#log], "DRINK!  12% mana")
    A.Show("fyi", nil);     eq(log[#log], "Top up?  (mana unknown)")

    profile.tiers.fyi.text = "%m% - all good"
    A.Show("fyi", 89); eq(log[#log], "89% - all good")
    profile.tiers.fyi.text = "100% fine"
    A.Show("fyi", 89); eq(log[#log], "100% fine", "no %m: shown as typed, literal % kept")
    profile.tiers.fyi.text = "   "
    A.Show("fyi", 89); eq(log[#log], "Top up?  89% mana", "blank: back to the default")

    -- Hidden mana: the % only reaches the game's formatter; literal % in the text survives.
    local ALL = { critical = true, low = true, heads = true, fyi = true }
    local function hidden(hasPercent)
      A.ShowHidden({ percent = hasPercent and 89 or "?", hasPercent = hasPercent,
        alpha = { critical = 0, low = 0, heads = 0, fyi = 1 }, has = ALL }, false)
    end
    profile.tiers.fyi.text = ""
    hidden(true)
    eq(layer.texts.fyi.text, "Top up?  89% mana"); eq(layer.texts.critical.text, "DRINK!  89% mana")
    hidden(false)
    eq(layer.texts.fyi.text, "Top up?", "no readable %: the number part is dropped")
    eq(layer.texts.critical.text, "DRINK!")
    profile.tiers.fyi.text = "%m% (%m%) - 50% off"
    hidden(true);  eq(layer.texts.fyi.text, "89% (89%) - 50% off")
    hidden(false); eq(layer.texts.fyi.text, "?% (?%) - 50% off", "other %m shapes: a ? in place of the number")
    profile.tiers.fyi.text = "100% fine"
    hidden(true);  eq(layer.texts.fyi.text, "100% fine")
  end)
  for _, n in ipairs(G) do _G[n] = saved[n] end
  if not ok then error(err, 0) end
end)
