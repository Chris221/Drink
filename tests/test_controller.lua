local FakeEnv = require("fake_env")
local ns = {}
load_addon(ns, "Drink/Logic.lua")
load_addon(ns, "Drink/Drinks.lua")
load_addon(ns, "Drink/Tally.lua")
load_addon(ns, "Drink/Defaults.lua")
load_addon(ns, "Drink/Controller.lua")

local function setup(envOverrides, tweak)
  local profile = deepcopy(ns.defaults.profile)
  if tweak then tweak(profile) end
  local env = FakeEnv.New(envOverrides)
  local ctrl = ns.Controller.New(profile, env)
  ctrl:SyncDrinking() -- what the glue does on PLAYER_ENTERING_WORLD
  return ctrl, env, profile
end

-- Fight from t to t+len, then let the deferred evaluation run.
local function fight(ctrl, env, len)
  ctrl:OnCombatStart()
  env:advance(len)
  ctrl:OnCombatEnd()
  env:advance(0)
end

local PARTY = { party = true }

test("controller: alert tier on combat end", function()
  local ctrl, env = setup({ mana = 15 })
  fight(ctrl, env, 10)
  eq(env.alerts, { { "critical", 15 } })
end)

test("controller: alert is deferred one frame", function()
  local ctrl, env = setup({ mana = 15 })
  ctrl:OnCombatStart(); env:advance(10); ctrl:OnCombatEnd()
  eq(#env.alerts, 0, "not before the deferred tick")
  env:advance(0)
  eq(#env.alerts, 1)
end)

test("controller: short fight ignored", function()
  local ctrl, env = setup({ mana = 15 })
  fight(ctrl, env, 2)
  eq(#env.alerts, 0)
end)

test("controller: full mana skipped unless skipAtFull off", function()
  local ctrl, env = setup({ mana = 100 })
  fight(ctrl, env, 10)
  eq(#env.alerts, 0)
  ctrl, env = setup({ mana = 100 }, function(p) p.alert.skipAtFull = false end)
  fight(ctrl, env, 10)
  eq(env.alerts, { { "fyi", 100 } })
end)

test("controller: disabled tier is silent", function()
  local ctrl, env = setup({ mana = 90 }, function(p) p.tiers.fyi.enabled = false end)
  fight(ctrl, env, 10)
  eq(#env.alerts, 0)
end)

test("controller: alert disabled entirely", function()
  local ctrl, env = setup({ mana = 10 }, function(p) p.alert.enabled = false end)
  fight(ctrl, env, 10)
  eq(#env.alerts, 0)
end)

test("controller: only-in-group suppresses solo alert", function()
  local ctrl, env = setup({ mana = 10 }, function(p) p.alert.onlyInGroup = true end)
  fight(ctrl, env, 10)
  eq(#env.alerts, 0)
  ctrl, env = setup({ mana = 10, group = PARTY }, function(p) p.alert.onlyInGroup = true end)
  fight(ctrl, env, 10)
  eq(#env.alerts, 1)
end)

test("controller: no-alerts-in-PvP skips the alert in battlegrounds and arenas only", function()
  eq(ns.defaults.profile.alert.skipInPvP, false, "off by default")
  local function alertsIn(instanceType, on)
    local ctrl, env = setup({ mana = 10 }, function(p) p.alert.skipInPvP = on end)
    ctrl:OnEnteringWorld(false, instanceType)
    fight(ctrl, env, 10)
    return #env.alerts
  end
  eq(alertsIn("pvp", true), 0, "battleground")
  eq(alertsIn("arena", true), 0, "arena")
  eq(alertsIn("none", true), 1, "open world")
  eq(alertsIn("party", true), 1, "dungeon")
  eq(alertsIn("pvp", false), 1, "setting off")
end)

test("controller: no-alerts-in-PvP leaves the drink button and hidden-mana path consistent", function()
  local drinks = { { itemID = 1, name = "Water", icon = 1, mana = 800, seconds = 30, conjured = false, count = 5 } }
  local ctrl, env = setup({ mana = 10, drinks = drinks }, function(p) p.alert.skipInPvP = true end)
  ctrl:OnEnteringWorld(false, "pvp")
  fight(ctrl, env, 10)
  eq(#env.alerts, 0)
  eq(env.buttonShows, { "Water" }, "the drink button still shows")
  ctrl, env = setup({ hiddenMana = true }, function(p) p.alert.skipInPvP = true end)
  ctrl:OnEnteringWorld(false, "pvp")
  fight(ctrl, env, 10)
  eq(#env.hiddenAlerts, 0, "hidden-mana alert skipped too")
end)

test("controller: dead player gets no alert and no report", function()
  local ctrl, env = setup({ mana = 10, dead = true, group = PARTY }, function(p) p.report.enabled = true end)
  fight(ctrl, env, 10)
  eq(#env.alerts, 0)
  eq(#env.sent, 0)
end)

test("controller: secret mana shows unknown tier and sends nothing", function()
  local ctrl, env = setup({ unknownMana = true, group = PARTY }, function(p) p.report.enabled = true end)
  fight(ctrl, env, 10); env:advance(3)
  eq(env.alerts, { { "unknown", nil } })
  env.drinking = true
  ctrl:OnAuraChanged()
  eq(#env.sent, 0)
end)

test("controller: re-entering combat cancels pending alert", function()
  local ctrl, env = setup({ mana = 10 })
  ctrl:OnCombatStart(); env:advance(10); ctrl:OnCombatEnd()
  ctrl:OnCombatStart()
  env:advance(0)
  eq(#env.alerts, 0)
end)

test("controller: re-entering combat cancels group wait", function()
  local ctrl, env = setup({ mana = 10, group = PARTY, groupCombat = true },
    function(p) p.alert.waitForGroup = true end)
  ctrl:OnCombatStart(); env:advance(10); ctrl:OnCombatEnd()
  env:advance(1)
  ctrl:OnCombatStart()
  env.groupCombat = false
  env:advance(5)
  eq(#env.alerts, 0)
end)

test("controller: waits for whole group when enabled", function()
  local ctrl, env = setup({ mana = 10, group = PARTY, groupCombat = true },
    function(p) p.alert.waitForGroup = true end)
  fight(ctrl, env, 10)
  env:advance(2)
  eq(#env.alerts, 0, "group still fighting")
  env.groupCombat = false
  env:advance(0.5)
  eq(env.alerts, { { "critical", 10 } })
end)

test("controller: group wait gives up after timeout", function()
  local ctrl, env = setup({ mana = 10, group = PARTY, groupCombat = true },
    function(p) p.alert.waitForGroup = true end)
  fight(ctrl, env, 10)
  env:advance(61)
  env.groupCombat = false
  env:advance(5)
  eq(#env.alerts, 0)
end)

test("controller: group wait ignored when solo", function()
  local ctrl, env = setup({ mana = 10, groupCombat = true }, function(p) p.alert.waitForGroup = true end)
  fight(ctrl, env, 10)
  eq(#env.alerts, 1)
end)

test("controller: announce once per drinking session", function()
  local ctrl, env = setup({ mana = 34, group = PARTY })
  env.drinking = true
  ctrl:OnAuraChanged(); ctrl:OnAuraChanged(); ctrl:OnAuraChanged()
  eq(env.sent, { { "[Drink] Drinking — 34% mana", "PARTY" } })
  eq(env.hidden, 1)
  env.drinking = false
  ctrl:OnAuraChanged()
  env:advance(6)
  env.drinking = true
  ctrl:OnAuraChanged()
  eq(#env.sent, 1, "second drink in the same break is not announced again")
  env.drinking = false
  ctrl:OnAuraChanged()
  fight(ctrl, env, 10)
  env.drinking = true
  ctrl:OnAuraChanged()
  eq(#env.sent, 2, "after a fight it is")
end)

test("controller: buffs the game hides don't count as standing up", function()
  local ctrl, env = setup({ mana = 30, group = PARTY })
  env.drinking = true; ctrl:OnAuraChanged()
  eq(env.sent, { { "[Drink] Drinking — 30% mana", "PARTY" } })
  env:advance(10)
  env.mana = 95
  env.drinking = nil; ctrl:OnAuraChanged() -- isDrinking() can't tell
  env:advance(3)
  eq(#env.sent, 1, "no Ready while the buff is hidden")
  env.drinking = false; ctrl:OnAuraChanged()
  env:advance(3)
  eq(env.sent[2], { "[Drink] Ready — 95% mana", "PARTY" })
end)

test("controller: announce respects below threshold", function()
  local ctrl, env = setup({ mana = 60, group = PARTY }, function(p) p.announce.below = 50 end)
  env.drinking = true
  ctrl:OnAuraChanged()
  eq(#env.sent, 0)
  env.drinking = false; ctrl:OnAuraChanged()
  env.mana = 40
  env.drinking = true; ctrl:OnAuraChanged()
  eq(env.sent, { { "[Drink] Drinking — 40% mana", "PARTY" } })
end)

test("controller: announce disabled sends nothing", function()
  local ctrl, env = setup({ mana = 30, group = PARTY }, function(p) p.announce.enabled = false end)
  env.drinking = true; ctrl:OnAuraChanged()
  eq(#env.sent, 0)
  eq(env.hidden, 1, "still dismisses alert")
end)

test("controller: solo drinking sends no chat", function()
  local ctrl, env = setup({ mana = 30, group = {} })
  env.drinking = true
  ctrl:OnAuraChanged()
  eq(#env.sent, 0)
end)

test("controller: end-of-fight report and dedup with announce", function()
  local ctrl, env = setup({ mana = 30, group = PARTY }, function(p) p.report.enabled = true end)
  fight(ctrl, env, 10)
  eq(env.sent, { { "[Drink] Mana: 30%", "PARTY" } })
  env:advance(2)
  env.drinking = true; ctrl:OnAuraChanged()
  eq(#env.sent, 1, "announce suppressed within dedup window")
  env.drinking = false; ctrl:OnAuraChanged()
  env:advance(4)
  env.drinking = true; ctrl:OnAuraChanged()
  eq(#env.sent, 2)
  eq(env.sent[2], { "[Drink] Drinking — 30% mana", "PARTY" })
end)

test("controller: custom or empty chat prefix on sent messages only", function()
  local ctrl, env = setup({ mana = 34, group = PARTY }, function(p) p.chatPrefix = "<Heals>" end)
  env.drinking = true; ctrl:OnAuraChanged()
  eq(env.sent, { { "<Heals> Drinking — 34% mana", "PARTY" } })
  ctrl, env = setup({ mana = 34, group = PARTY }, function(p) p.chatPrefix = "" end)
  env.drinking = true; ctrl:OnAuraChanged()
  eq(env.sent, { { "Drinking — 34% mana", "PARTY" } })
  ctrl:Preview("announce")
  eq(env.printed, { "[Drink] would send: Drinking — 34% mana" })
  ctrl, env = setup({ mana = 34, group = PARTY, locked = true }, function(p) p.chatPrefix = "<Heals>" end)
  env.drinking = true; ctrl:OnAuraChanged()
  eq(env.printed, { "[Drink] (chat locked) Drinking — 34% mana" }, "local lines keep [Drink] only")
end)

test("controller: report only below threshold", function()
  local ctrl, env = setup({ mana = 60, group = PARTY }, function(p) p.report.enabled = true end)
  fight(ctrl, env, 10)
  eq(#env.sent, 0)
end)

test("controller: chat lockdown prints locally instead", function()
  local ctrl, env = setup({ mana = 34, group = PARTY, locked = true })
  env.drinking = true; ctrl:OnAuraChanged()
  eq(#env.sent, 0)
  eq(env.printed, { "[Drink] (chat locked) Drinking — 34% mana" })
end)

test("controller: previews never send chat", function()
  local ctrl, env = setup({ mana = 34, group = PARTY })
  ctrl:Preview("announce")
  eq(#env.sent, 0)
  eq(env.printed, { "[Drink] would send: [Drink] Drinking — 34% mana" })
  ctrl:Preview("report")
  eq(env.printed[2], "[Drink] would send: [Drink] Mana: 34%")
  ctrl:Preview("low")
  eq(env.alerts, { { "low", 35 } })
  ctrl:Preview("critical"); ctrl:Preview("fyi"); ctrl:Preview("heads"); ctrl:Preview("unknown")
  eq(env.alerts[2], { "critical", 12 })
  eq(env.alerts[3], { "fyi", 90 })
  eq(env.alerts[4], { "heads", 65 })
  eq(env.alerts[5], { "unknown", nil })
end)

test("controller: preview with unknown mana uses sample 42", function()
  local ctrl, env = setup({ unknownMana = true, group = PARTY })
  ctrl:Preview("announce")
  eq(env.printed, { "[Drink] would send: [Drink] Drinking — 42% mana" })
end)

test("controller: character without a mana pool gets nothing", function()
  local ctrl, env = setup({ noMana = true, unknownMana = true, group = PARTY },
    function(p) p.report.enabled = true end)
  fight(ctrl, env, 10)
  eq(#env.alerts, 0)
  env.drinking = true; ctrl:OnAuraChanged()
  eq(#env.sent, 0)
end)

-- Final-review fixes -------------------------------------------------------

test("controller: drink already in progress at load is not re-announced (reload)", function()
  local profile = deepcopy(ns.defaults.profile)
  local env = FakeEnv.New({ mana = 80, group = PARTY, drinking = true })
  local ctrl = ns.Controller.New(profile, env)
  ctrl:OnAuraChanged()            -- first aura event after /reload
  ctrl:OnAuraChanged()
  eq(#env.sent, 0)
  env.drinking = false; ctrl:OnAuraChanged()
  env:advance(10)
  env.drinking = true; ctrl:OnAuraChanged()
  eq(#env.sent, 1, "next real drink announces")
end)

test("controller: SyncDrinking at world entry while drinking suppresses announce", function()
  local profile = deepcopy(ns.defaults.profile)
  local env = FakeEnv.New({ mana = 80, group = PARTY, drinking = true })
  local ctrl = ns.Controller.New(profile, env)
  ctrl:SyncDrinking()
  ctrl:OnAuraChanged()
  eq(#env.sent, 0)
end)

test("controller: SetProfile keeps drinking state and dedup", function()
  local ctrl, env = setup({ mana = 30, group = PARTY })
  env.drinking = true; ctrl:OnAuraChanged()
  eq(#env.sent, 1)
  ctrl:SetProfile(deepcopy(ns.defaults.profile))
  ctrl:OnAuraChanged()
  eq(#env.sent, 1, "no re-announce after profile switch")
end)

test("controller: SetProfile cancels a pending group wait from the old profile", function()
  local ctrl, env = setup({ mana = 10, group = PARTY, groupCombat = true },
    function(p) p.alert.waitForGroup = true end)
  fight(ctrl, env, 10)
  local newp = deepcopy(ns.defaults.profile)
  newp.alert.enabled = false
  ctrl:SetProfile(newp)
  env.groupCombat = false
  env:advance(1)
  eq(#env.alerts, 0)
end)

test("controller: drinking during group wait skips alert and report", function()
  local ctrl, env = setup({ mana = 30, group = PARTY, groupCombat = true },
    function(p) p.alert.waitForGroup = true; p.report.enabled = true end)
  fight(ctrl, env, 10)
  env:advance(1)
  env.drinking = true; ctrl:OnAuraChanged()
  eq(env.sent, { { "[Drink] Drinking — 30% mana", "PARTY" } })
  env:advance(10)
  env.groupCombat = false
  env:advance(0.5)
  eq(#env.alerts, 0, "no DRINK alert while already drinking")
  eq(#env.sent, 1, "no report after the announce")
end)

test("controller: new pull hides a visible alert", function()
  local ctrl, env = setup({ mana = 10 })
  fight(ctrl, env, 10)
  eq(#env.alerts, 1)
  local before = env.hidden
  ctrl:OnCombatStart()
  eq(env.hidden, before + 1)
end)

test("controller: no drinking announce at full mana (buff food / feasts)", function()
  local ctrl, env = setup({ mana = 100, group = PARTY })
  env.drinking = true; ctrl:OnAuraChanged()
  eq(#env.sent, 0)
end)

test("controller: aura changes during combat are ignored; combat resets drinking", function()
  local ctrl, env = setup({ mana = 30, group = PARTY })
  env.inCombat = true
  env.drinking = true; ctrl:OnAuraChanged()
  eq(#env.sent, 0)
  eq(env.hidden, 0, "no scan side effects in combat")
  env.inCombat = false
  env.drinking = true; ctrl:OnAuraChanged()
  eq(#env.sent, 1)
  ctrl:OnCombatStart()            -- drink buff is lost on entering combat
  env.drinking = false
  ctrl:OnCombatEnd(); env:advance(10)
  env.drinking = true; ctrl:OnAuraChanged()
  eq(#env.sent, 2, "next drink after combat announces even without a falling-edge event")
end)

test("controller: solo, the drinking message is shown just to me (toggle)", function()
  local ctrl, env = setup({ mana = 30, group = {} })
  env.drinking = true
  ctrl:OnAuraChanged()
  eq(#env.sent, 0, "never sent to a channel")
  eq(env.printed, { "[Drink] Drinking — 30% mana" })

  ctrl, env = setup({ mana = 30, group = {} }, function(p) p.announce.soloLocal = false end)
  env.drinking = true
  ctrl:OnAuraChanged()
  eq(#env.printed, 0, "off: silent when solo")
end)

test("controller: solo end-of-fight report is shown just to me (toggle)", function()
  local ctrl, env = setup({ mana = 30, group = {} }, function(p) p.report.enabled = true end)
  fight(ctrl, env, 10)
  eq(#env.sent, 0)
  eq(env.printed, { "[Drink] Mana: 30%" })
end)

test("controller: in a group the message still goes to the group, not printed", function()
  local ctrl, env = setup({ mana = 30, group = PARTY })
  env.drinking = true
  ctrl:OnAuraChanged()
  eq(env.sent, { { "[Drink] Drinking — 30% mana", "PARTY" } })
  eq(#env.printed, 0)
end)

test("controller: a forced channel you're not in doesn't count as solo", function()
  local ctrl, env = setup({ mana = 30, group = PARTY }, function(p) p.announce.channel = "RAID" end)
  env.drinking = true
  ctrl:OnAuraChanged()
  eq(#env.sent, 0); eq(#env.printed, 0)
end)

-- _forever_: UnitPower is a secret value in combat and can still be secret on the first
-- frame after PLAYER_REGEN_ENABLED. Wait briefly for a readable value.
test("controller: mana still secret right after combat is re-read once readable", function()
  local ctrl, env = setup({ mana = 43, unknownMana = true }, function(p) p.report.enabled = true end)
  fight(ctrl, env, 10)
  eq(#env.alerts, 0, "no 'unknown' alert while waiting")
  env.unknownMana = false
  env:advance(0.5)
  eq(env.alerts, { { "low", 43 } })
  eq(env.printed, { "[Drink] Mana: 43%" }, "solo report uses the real value")
end)

test("controller: mana that stays secret shows unknown after the short wait", function()
  local ctrl, env = setup({ mana = 43, unknownMana = true })
  fight(ctrl, env, 10)
  env:advance(1.9)
  eq(#env.alerts, 0)
  env:advance(0.2)
  eq(env.alerts, { { "unknown", nil } })
end)

test("controller: a pull during the mana wait cancels it", function()
  local ctrl, env = setup({ mana = 43, unknownMana = true })
  fight(ctrl, env, 10)
  ctrl:OnCombatStart()
  env.unknownMana = false
  env:advance(5)
  eq(#env.alerts, 0)
end)

-- _forever_: mana is hidden (secret) all the time ---------------------------------

test("hidden: alert is drawn by the game straight away, no 'unknown', no wait", function()
  local ctrl, env = setup({ hiddenMana = true })
  fight(ctrl, env, 10)
  eq(env.hiddenAlerts, { { sound = false } })
  eq(#env.alerts, 0)
end)

test("hidden: sound only when the game confirms low mana", function()
  local ctrl, env = setup({ hiddenMana = true, lowConfirmed = true })
  fight(ctrl, env, 10)
  eq(env.hiddenAlerts, { { sound = true } })
end)

test("hidden: alert respects enabled and only-in-group", function()
  local ctrl, env = setup({ hiddenMana = true }, function(p) p.alert.enabled = false end)
  fight(ctrl, env, 10)
  eq(#env.hiddenAlerts, 0)
  ctrl, env = setup({ hiddenMana = true }, function(p) p.alert.onlyInGroup = true end)
  fight(ctrl, env, 10)
  eq(#env.hiddenAlerts, 0)
end)

test("hidden: end-of-fight report prints locally after every fight, even in a group", function()
  local ctrl, env = setup({ hiddenMana = true, group = PARTY }, function(p) p.report.enabled = true end)
  fight(ctrl, env, 10)
  eq(env.hiddenPrints, { "Mana: %m%" })
  eq(#env.sent, 0)
end)

test("hidden: drinking in a group sends 'Drinking' and shows the % to me", function()
  local ctrl, env = setup({ hiddenMana = true, group = PARTY })
  env.drinking = true; ctrl:OnAuraChanged()
  eq(env.sent, { { "[Drink] Drinking", "PARTY" } })
  eq(env.hiddenPrints, { "Drinking — %m% mana" })
end)

test("hidden: drinking solo shows the % to me only (toggle)", function()
  local ctrl, env = setup({ hiddenMana = true })
  env.drinking = true; ctrl:OnAuraChanged()
  eq(#env.sent, 0)
  eq(env.hiddenPrints, { "Drinking — %m% mana" })
  ctrl, env = setup({ hiddenMana = true }, function(p) p.announce.soloLocal = false end)
  env.drinking = true; ctrl:OnAuraChanged()
  eq(#env.hiddenPrints, 0)
end)

test("hidden: drinking announcement off sends nothing", function()
  local ctrl, env = setup({ hiddenMana = true, group = PARTY }, function(p) p.announce.enabled = false end)
  env.drinking = true; ctrl:OnAuraChanged()
  eq(#env.sent, 0); eq(#env.hiddenPrints, 0)
end)

test("hidden: chat lockdown prints the group line locally instead", function()
  local ctrl, env = setup({ hiddenMana = true, group = PARTY, locked = true })
  env.drinking = true; ctrl:OnAuraChanged()
  eq(#env.sent, 0)
  eq(env.printed, { "[Drink] (chat locked) Drinking" })
end)

-- Held group messages: paused, or "only in dungeons and raids" while outside one.
-- A held message is handled as if solo (its soloLocal toggle), with a tag on my local line.

local function sitDown(ctrl, env) env.drinking = true; ctrl:OnAuraChanged() end

test("held: paused in a party, Drinking prints tagged locally, nothing sent", function()
  local ctrl, env = setup({ mana = 30, group = PARTY })
  ctrl.store.paused = true
  sitDown(ctrl, env)
  eq(#env.sent, 0)
  eq(env.printed, { "[Drink] (paused) Drinking — 30% mana" })
end)

test("held: follows the solo toggle (soloLocal off = silent)", function()
  local ctrl, env = setup({ mana = 30, group = PARTY }, function(p) p.announce.soloLocal = false end)
  ctrl.store.paused = true
  sitDown(ctrl, env)
  eq(#env.sent, 0); eq(#env.printed, 0)
end)

test("held: instanceOnly holds outside a dungeon or raid, sends inside", function()
  for _, it in ipairs({ "none", "pvp", "arena", "scenario", false }) do
    local ctrl, env = setup({ mana = 30, group = PARTY }, function(p) p.instanceOnly = true end)
    ctrl.instanceType = it or nil
    sitDown(ctrl, env)
    eq(#env.sent, 0, tostring(it))
    eq(env.printed, { "[Drink] (outside a dungeon) Drinking — 30% mana" }, tostring(it))
  end
  for _, it in ipairs({ "party", "raid" }) do
    local ctrl, env = setup({ mana = 30, group = PARTY }, function(p) p.instanceOnly = true end)
    ctrl.instanceType = it
    sitDown(ctrl, env)
    eq(env.sent, { { "[Drink] Drinking — 30% mana", "PARTY" } }, it)
    eq(#env.printed, 0, it)
  end
end)

test("held: instanceOnly is off by default", function()
  eq(ns.defaults.profile.instanceOnly, false)
  local ctrl, env = setup({ mana = 30, group = PARTY })
  ctrl.instanceType = "none"
  sitDown(ctrl, env)
  eq(env.sent, { { "[Drink] Drinking — 30% mana", "PARTY" } })
end)

test("held: paused tag wins over outside-a-dungeon", function()
  local ctrl, env = setup({ mana = 30, group = PARTY }, function(p) p.instanceOnly = true end)
  ctrl.instanceType = "none"
  ctrl.store.paused = true
  sitDown(ctrl, env)
  eq(env.printed, { "[Drink] (paused) Drinking — 30% mana" })
end)

test("held: the end-of-fight report is held too", function()
  local ctrl, env = setup({ mana = 30, group = PARTY }, function(p) p.report.enabled = true end)
  ctrl.store.paused = true
  fight(ctrl, env, 10)
  eq(#env.sent, 0)
  eq(env.printed, { "[Drink] (paused) Mana: 30%" })
end)

test("held: chat lockdown while paused says paused", function()
  local ctrl, env = setup({ mana = 30, group = PARTY, locked = true })
  ctrl.store.paused = true
  sitDown(ctrl, env)
  eq(#env.sent, 0)
  eq(env.printed, { "[Drink] (paused) Drinking — 30% mana" })
end)

test("held: forced channel you're not in stays silent while paused", function()
  local ctrl, env = setup({ mana = 30, group = PARTY }, function(p) p.announce.channel = "RAID" end)
  ctrl.store.paused = true
  sitDown(ctrl, env)
  eq(#env.sent, 0); eq(#env.printed, 0)
end)

test("held: Ready follows where Drinking went (no late Ready after resume)", function()
  local ctrl, env = setup({ mana = 30, group = PARTY })
  ctrl.store.paused = true
  sitDown(ctrl, env)
  ctrl.store.paused = nil                       -- /drink resume mid-drink
  env.mana = 95; env.drinking = false; ctrl:OnAuraChanged(); env:advance(3)
  eq(#env.sent, 0, "no Ready for a Drinking the group never saw")
  eq(env.printed, { "[Drink] (paused) Drinking — 30% mana" })
end)

test("held: Drinking sent, then paused, Ready is held", function()
  local ctrl, env = setup({ mana = 30, group = PARTY }, function(p) p.ready.soloLocal = true end)
  sitDown(ctrl, env)
  ctrl.store.paused = true
  env:advance(10)
  env.mana = 95; env.drinking = false; ctrl:OnAuraChanged(); env:advance(3)
  eq(env.sent, { { "[Drink] Drinking — 30% mana", "PARTY" } })
  eq(env.printed, { "[Drink] (paused) Ready — 95% mana" })
end)

test("held: after a new fight, Ready goes to the group again once resumed", function()
  local ctrl, env = setup({ mana = 30, group = PARTY })
  ctrl.store.paused = true
  sitDown(ctrl, env)
  ctrl.store.paused = nil
  env.drinking = false; ctrl:OnAuraChanged(); env:advance(3)
  fight(ctrl, env, 10)
  env:advance(10)
  sitDown(ctrl, env); env:advance(10)
  env.mana = 95; env.drinking = false; ctrl:OnAuraChanged(); env:advance(3)
  eq(env.sent, { { "[Drink] Drinking — 30% mana", "PARTY" }, { "[Drink] Ready — 95% mana", "PARTY" } })
end)

test("hidden: paused drinking sends nothing, shows the tagged % to me", function()
  local ctrl, env = setup({ hiddenMana = true, group = PARTY })
  ctrl.store.paused = true
  sitDown(ctrl, env)
  eq(#env.sent, 0)
  eq(env.hiddenPrints, { "(paused) Drinking — %m% mana" })
end)

test("hidden: paused with soloLocal off shows nothing", function()
  local ctrl, env = setup({ hiddenMana = true, group = PARTY }, function(p) p.announce.soloLocal = false end)
  ctrl.store.paused = true
  sitDown(ctrl, env)
  eq(#env.sent, 0); eq(#env.hiddenPrints, 0)
end)

-- /drink pause and /drink resume -------------------------------------------

test("pause: in a group pauses, solo refuses, twice says already", function()
  local ctrl = setup({ group = PARTY })
  eq(ctrl:IsPaused(), false)
  eq(ctrl:Pause(), "paused"); eq(ctrl.store.paused, true); eq(ctrl:IsPaused(), true)
  eq(ctrl:Pause(), "already")
  ctrl = setup({ group = {} })
  eq(ctrl:Pause(), "solo"); eq(ctrl.store.paused, nil); eq(ctrl:IsPaused(), false)
end)

test("pause: resume clears it; resume when not paused is false", function()
  local ctrl = setup({ group = PARTY })
  eq(ctrl:Resume(), false)
  ctrl:Pause()
  eq(ctrl:Resume(), true); eq(ctrl.store.paused, nil)
end)

test("pause: leaving the group resumes and says so", function()
  local ctrl, env = setup({ group = PARTY })
  ctrl:Pause()
  env.group = {}; ctrl:OnGroupChanged()
  eq(ctrl.store.paused, nil)
  eq(env.printed, { "|cff33ccffDrink|r: group messages back on (left the group)." })
  ctrl:OnGroupChanged()
  eq(#env.printed, 1, "said once")
end)

test("pause: still grouped (party->raid, LFG instance group) keeps the pause", function()
  local ctrl, env = setup({ group = PARTY })
  ctrl:Pause()
  env.group = { raid = true }; ctrl:OnGroupChanged()
  env.group = { party = true, instance = true }; ctrl:OnGroupChanged()
  env.group = { instance = true }; ctrl:OnGroupChanged()
  eq(ctrl.store.paused, true); eq(#env.printed, 0)
end)

test("pause: group changes while not paused say nothing", function()
  local ctrl, env = setup({ group = {} })
  ctrl:OnGroupChanged()
  eq(#env.printed, 0)
end)

test("pause: survives /reload (same saved table, new controller)", function()
  local profile = deepcopy(ns.defaults.profile)
  local store = {}
  local env = FakeEnv.New({ group = PARTY })
  ns.Controller.New(profile, env, store):Pause()
  local again = ns.Controller.New(profile, env, store)
  eq(again:IsPaused(), true)
end)
