-- Combat / drinking state machine. Talks to the game only through `env`
-- (tests/fake_env.lua is a full stub of that contract).
local ADDON, ns = ...
local Logic = ns.Logic
local L = ns.L or function(s) return s end

local Controller = {}
Controller.__index = Controller
ns.Controller = Controller

local SAMPLE_PCT = { fyi = 90, heads = 65, low = 35, critical = 12 }
local POLL_INTERVAL = 0.5
-- Mana unreadable and the game can't draw it either (no curve API): re-read it a few times
-- before giving up and showing "mana unknown". (_forever_'s always-secret mana skips this.)
local MANA_POLL, MANA_WAIT = 0.25, 2
local STOCK_DELAY = 3     -- seconds after a loading screen, so bag item data has settled
local MAGE_SECONDS = 10   -- how long the "ask a mage" button stays up
local MIDRUN_LINE_DELAY = 5 -- let the drink alert have its time before the stock line replaces it
local REFILL_GRACE = 5   -- keep the estimate briefly for back-to-back drinks
local READY_GRACE = 2     -- the drink buff ending isn't standing up: wait for a 2nd drink or a pull

-- store: this character's saved table (dungeon run tally, see Tally.lua).
function Controller.New(profile, env, store)
  store = store or {}
  store.runs = store.runs or {}
  return setmetatable({
    p = profile,
    env = env,
    store = store,
    gen = 0,              -- bumps on every combat transition; stale callbacks compare against it
    combatStart = nil,
    drinking = nil,       -- nil = not yet observed (e.g. right after /reload): first observation is not an edge
    lastPost = nil,
    announcedAt = nil,
    downtime = ns.Drinks.NewDowntime(),
    costs = {},
    buttonToken = 0,      -- bumps on every button show; a hide timer only acts on its own show
    -- A "break" is the time between two fights: one Drinking and one Ready post per break.
    announcedThisBreak = false,
    readyThisBreak = false,
    drinkHeld = nil,      -- why this break's Drinking was kept from the group (Ready follows it)
    drinkToken = 0,       -- bumps on every drink start; the pull watcher only acts on its own drink
    lastRec = nil,        -- last recommended drink: what the drink stats assume I'm drinking
    lastRegen = nil,      -- mana regen when it was recommended, before sitting (see PrintDrinkStats)
    instanceType = nil,
    stockWasLow = nil,    -- result of the last stock check in this instance
    mageName = nil,       -- set while the "ask a mage" button is showing
    mageToken = 0,
    drinkStartedAt = nil, -- when the drink I'm timing began (only drinks that count)
    drinkEnds = nil,      -- when the drink buff runs out, where the game says
    pullCounted = false,  -- one mid-drink pull per break
    worldToken = 0,       -- bumps on every loading screen; a pending "left the dungeon" checks it
  }, Controller)
end

-- Swap profiles (AceDB profile change) without losing drinking / dedup / pending-timer state.
function Controller:SetProfile(profile)
  self.p = profile
  self.lastRec, self.lastRegen, self.lastFYI = nil, nil, nil
end

-- Record the current drinking state without announcing (PLAYER_ENTERING_WORLD).
function Controller:SyncDrinking()
  if self.env.inCombatNow() then return end
  self.drinking = self.env.isDrinking() and true or false
end

local function inGroup(state)
  return state and (state.party or state.raid or state.instance) and true or false
end

function Controller:OnCombatStart()
  self.gen = self.gen + 1
  self.combatStart = self.env.now()
  self.lastRec, self.lastRegen = nil, nil
  self.startMana = self.p.alert.predict and self.env.getManaPct() or nil
  if self.drinking and self.drinkStartedAt then self:CountPull() end -- still seated when it reached me
  self:StopDrinkClock()
  self.drinking = false   -- entering combat removes the drink buff; aura scans pause in combat
  self.downtime:RecordStart(self.combatStart)
  self.env.hideAlert()    -- don't carry a DRINK alert / red flash into the next pull
  self.env.hideDrinkButton() -- runs before combat lockdown applies; never leave a stale button
  self.announcedThisBreak = false
  self.readyThisBreak = false
  self.drinkHeld = nil
  if self.mageName then self:HideMage() end
end

function Controller:OnCombatEnd()
  self.gen = self.gen + 1
  local gen, env = self.gen, self.env
  local now = env.now()
  self.downtime:RecordEnd(now)
  self.pullCounted = false
  local run = self:Run()
  if run then
    run.fights = run.fights + 1
    run.seen = env.wallTime()
  end
  env.hideDrinkButton()
  -- Unknown start (e.g. loaded mid-fight) counts as a long fight.
  local duration = self.combatStart and (now - self.combatStart) or math.huge
  self.combatStart = nil
  -- Sample immediately, before waiting for party members or regenerating between pulls.
  if self.startMana and duration >= self.p.alert.minFightSeconds and not env.isDead() and env.manaIsActive() then
    local pct = env.getManaPct()
    if pct and pct < self.startMana then
      table.insert(self.costs, self.startMana - pct)
      if #self.costs > 5 then table.remove(self.costs, 1) end
    end
  end
  self.startMana = nil

  if self.p.alert.waitForGroup and inGroup(env.groupState()) then
    local started = now
    local function check()
      if gen ~= self.gen then return end
      if not env.groupInCombat() then
        self:EvaluateWhenReadable(duration, now, gen)
      elseif env.now() - started < self.p.alert.waitTimeout then
        env.after(POLL_INTERVAL, check)
      end
    end
    env.after(0, check)
  else
    env.after(0, function()
      if gen == self.gen then self:EvaluateWhenReadable(duration, now, gen) end
    end)
  end
end

function Controller:EvaluateWhenReadable(duration, endedAt, gen)
  local env = self.env
  local started = env.now()
  local function try()
    if gen ~= self.gen then return end -- a new pull started meanwhile
    if env.getManaPct() or env.manaHidden() or not env.hasMana() or env.now() - started >= MANA_WAIT then
      self:Evaluate(duration, endedAt)
    else
      env.after(MANA_POLL, try)
    end
  end
  try()
end

-- endedAt: when combat ended; anything announced since then makes the report redundant.
function Controller:Evaluate(duration, endedAt)
  local p, env = self.p, self.env
  if env.isDead() or not env.hasMana() then return end
  if duration < p.alert.minFightSeconds then return end
  local pct = env.getManaPct()
  -- _forever_: mana is a secret value. The game draws it, but the addon can't compare it,
  -- so tiers are picked by the game (curves) and thresholds can't apply.
  local hidden = pct == nil and env.manaHidden()
  local confirmedLow = hidden and env.lowManaConfirmed()

  local a = p.alert
  if pct and (pct < p.cutoffs.fyi or pct == 100) then self.lastFYI = nil end
  local quiet = a.smart and not inGroup(env.groupState())
  -- Fighting on another resource (bear or cat form, shadow, elemental...): mana isn't what
  -- I'm spending, so only speak up when it is actually low.
  local lowOnly = a.lowOnlyOffResource and not env.manaIsActive()
  local alertOnly = false
  if lowOnly then
    if hidden then
      -- The game still draws the alert (Low and Critical only); the rest needs confirmed low.
      alertOnly = not confirmedLow
    else
      local tier = Logic.GetTier(pct, p.cutoffs)
      if tier ~= "low" and tier ~= "critical" then return end
    end
  end

  if a.enabled
    and not self.drinking -- already drinking (e.g. sat down while waiting for the group)
    and not (a.skipAtFull and pct == 100)
    and not (a.onlyInGroup and not inGroup(env.groupState()))
    and not (a.skipInPvP and (self.instanceType == "pvp" or self.instanceType == "arena")) then
    if hidden then
      env.showAlertHidden(confirmedLow, lowOnly or quiet)
    else
      local tier = Logic.GetTier(pct, p.cutoffs)
      local t = p.tiers[tier]
      if tier == "unknown" or (t and t.enabled) then
        local minor = tier == "fyi" or tier == "heads"
        local repeatFYI = tier == "fyi" and self.lastFYI and pct > self.lastFYI - 5
        if not (a.smart and ((minor and quiet) or repeatFYI)) then
          if tier == "fyi" then self.lastFYI = pct end
          local pulls
          if a.predict and pct and #self.costs >= 3 then
            local total = 0
            for _, cost in ipairs(self.costs) do total = total + cost end
            pulls = math.floor(pct * #self.costs / total)
          end
          env.showAlert(tier, pct, pulls)
        end
      end
    end
  end

  if alertOnly then return end

  local r = p.report
  local announcedSinceEnd = self.announcedAt and endedAt and self.announcedAt >= endedAt
  if r.enabled and not announcedSinceEnd then
    if hidden then
      env.printHidden(r.template) -- the number can't be sent to chat, only shown to me
    elseif pct and pct < r.below then
      self:Post(Logic.FormatMessage(r.template, pct), r.channel, r.soloLocal)
    end
  end

  local rc = p.recommend
  if rc.enabled and not self.drinking and (hidden or (pct and (rc.below >= 100 or pct < rc.below))) then
    self:ShowRecommendation()
  end

  self:MidRunStock()
end

-- Inside an instance: warn once when the drink count drops below the threshold.
function Controller:MidRunStock()
  local env, st = self.env, self.p.stock
  if not (st.enabled and st.midRun) then return end
  if self.instanceType ~= "party" and self.instanceType ~= "raid" then return end
  local max = env.getMaxMana()
  if not max then return end
  local need, usual = self:StockNeed()
  local summary = ns.Drinks.StockSummary(env.getUsableDrinks(), max, need)
  if usual then summary.need = need end
  local wasLow = self.stockWasLow
  self.stockWasLow = summary.low
  if not summary.low or wasLow then return end
  local detail = summary.breakdown ~= "" and (" (" .. summary.breakdown .. ")") or ""
  env.print("[Drink] " .. L("STOCK UP") .. ": " .. summary.total .. (ns.localized and (" " .. L("Remaining")) or " drinks left") .. detail)
  local gen = self.gen
  env.after(MIDRUN_LINE_DELAY, function()
    -- Not while I'm sitting: a PULL warning matters more than the stock line (chat has it).
    if gen == self.gen and not self.drinking then env.showStock(summary) end
  end)
end

-- Drink recommendation ------------------------------------------------------

function Controller:Recommend()
  local env, rc = self.env, self.p.recommend
  local pct, max = env.getManaPct(), env.getMaxMana()
  if not max then return nil end
  local deficit
  if pct then
    deficit = math.floor(max * (100 - pct) / 100)
  elseif env.manaHidden() then
    deficit = max -- missing mana unknown: offer a full refill
  else
    return nil
  end
  return ns.Drinks.Pick(env.getUsableDrinks(), deficit, {
    favorite = rc.favorite,
    preferConjured = rc.preferConjured,
    downtime = rc.useDowntime and self.downtime:Estimate() or nil,
  })
end

-- Shows the button for the configured seconds; returns the drink or nil.
function Controller:ShowRecommendation()
  local env = self.env
  local rec, reason = self:Recommend()
  self.lastRec, self.lastRegen = nil, nil
  if not rec then
    env.hideDrinkButton()
    return nil
  end
  local regen = env.getManaRegen()
  if not env.showDrinkButton(rec, self.downtime:Estimate(), regen, reason) then return nil end
  self.lastRec, self.lastRegen = rec, regen
  self.buttonToken = self.buttonToken + 1
  local token, gen = self.buttonToken, self.gen
  env.after(self.p.recommend.seconds, function()
    if token ~= self.buttonToken or gen ~= self.gen then return end
    env.hideDrinkButton()
    if not self.drinking then self.lastRec, self.lastRegen = nil, nil end
  end)
  return rec
end

function Controller:DowntimeInfo()
  return { estimate = self.downtime:Estimate(), count = self.downtime:Count() }
end

function Controller:OnZoneChanged()
  self.downtime:Reset()
  self.costs, self.startMana, self.lastFYI = {}, nil, nil
  self.lastRec, self.lastRegen = nil, nil
end

-- Stock check ---------------------------------------------------------------

function Controller:OnEnteringWorld(isReload, instanceType, instanceName)
  local wasInside = self.instanceType == "party" or self.instanceType == "raid"
  self.instanceType = instanceType
  if isReload then return end -- the open run is saved: it simply carries on
  self:TrackRun(wasInside, instanceName)
  self.stockWasLow = nil
  self:OnZoneChanged()
  if self.p.stock.enabled and (instanceType == "party" or instanceType == "raid") then
    -- Skip while dead/ghost (corpse run): items may read as unusable and falsely say STOCK UP.
    local token = self.worldToken
    self.env.after(STOCK_DELAY, function()
      if self.worldToken ~= token or not self.p.stock.enabled then return end
      local env = self.env
      if env.isDead() then return end
      -- Not fighting on mana (bear or cat form, shadow...): don't nag about drinks.
      if self.p.alert.lowOnlyOffResource and not env.manaIsActive() then return end
      self:StockCheck()
    end)
  end
end

function Controller:Vendor()
  local env, stock = self.env, self.p.stock
  if not stock.enabled or not stock.vendor or env.inCombatNow() or not env.hasMana() then return end
  if self.p.alert.lowOnlyOffResource and not env.manaIsActive() then return end
  local max = env.getMaxMana()
  if not max then return end
  local need = self:StockNeed()
  local summary = ns.Drinks.StockSummary(env.getUsableDrinks(), max, need)
  if summary.low then
    summary.need = need
    env.showStock(summary)
    env.print("[Drink] " .. L("STOCK UP") .. " · " .. summary.total .. "/" .. need)
  end
end

function Controller:StockCheck()
  local env = self.env
  local max = env.getMaxMana()
  if not env.hasMana() or not max then return end
  local drinks = env.getUsableDrinks()
  local need, usual = self:StockNeed()
  local summary = ns.Drinks.StockSummary(drinks, max, need)
  if usual then summary.need = need end
  self.stockWasLow = summary.low
  env.showStock(summary)
  if summary.breakdown ~= "" then
    env.print("[Drink] " .. L("In your bags") .. ": " .. summary.breakdown)
  else
    env.print("[Drink] " .. L("No drinks in your bags."))
  end
  if usual then env.print("[Drink] " .. ns.Tally.UsualLine(self.store.run.name, usual)) end
  if self.mageName then self:HideMage() end
  self:OfferMage(summary, drinks)
end

-- How many drinks I should be carrying. In a dungeon I've run before: the most one of the
-- kept runs took, less what this run has used so far (returned with those past figures).
-- Anywhere else: the fixed number from the options.
function Controller:StockNeed()
  local st, run = self.p.stock, self:Run()
  local usual = st.learn and run and ns.Tally.Usual(self.store, run.name) or nil
  if not usual then return st.threshold end
  if usual.most == 0 then return 0, usual end -- never needed a drink here: nothing to nag about
  return math.max(1, usual.most - run.drinks), usual
end

-- Dungeon run tally ---------------------------------------------------------------

-- The run I'm in, while I'm inside its dungeon or raid; nil anywhere else or with the tally off.
function Controller:Run()
  if not self.p.tally.enabled then return nil end
  if self.instanceType ~= "party" and self.instanceType ~= "raid" then return nil end
  return self.store.run
end

-- A loading screen. Landing in a dungeon or raid starts a run or carries one on; landing
-- anywhere else alive finishes it. Dead is a corpse run: the run stays open.
function Controller:TrackRun(wasInside, name)
  local env, store = self.env, self.store
  self.worldToken = self.worldToken + 1
  if not self.p.tally.enabled then return end
  if self.instanceType == "party" or self.instanceType == "raid" then
    if name then
      ns.Tally.Open(store, name, env.wallTime())
    else
      ns.Tally.Close(store) -- no name to file it under: don't count into somebody else's run
    end
    return
  end
  if not store.run then return end
  local token = self.worldToken
  env.after(STOCK_DELAY, function() -- dead-or-ghost has settled by now
    if token ~= self.worldToken or env.isDead() then return end
    local done, dungeon = ns.Tally.Close(store)
    if done and wasInside then
      local max = env.getMaxMana()
      if max then done.remaining = ns.Drinks.StockSummary(env.getUsableDrinks(), max, 0).total end
      if self.p.tally.expanded and env.history and not env.inCombatNow() then env.history(store, dungeon) end
    end
    if done and wasInside and self.p.tally.summary then
      env.print("[Drink] " .. ns.Tally.RunLine(dungeon, done))
    end
  end)
end

function Controller:CountDrink()
  local run = self:Run()
  if not run then return end
  if not self.drinkStartedAt then run.breaks = (run.breaks or run.drinks) + 1 end
  run.drinks = run.drinks + 1
  run.seen = self.env.wallTime()
end

function Controller:StopDrinkClock()
  local run, at = self:Run(), self.drinkStartedAt
  self.drinkStartedAt = nil
  if run and at then run.seconds = run.seconds + (self.env.now() - at) end
end

function Controller:CountPull()
  local run = self:Run()
  if not run or self.pullCounted then return end
  self.pullCounted = true
  run.pulls = run.pulls + 1
end

function Controller:RunLines() return ns.Tally.List(self.store) end
function Controller:ForgetRuns() ns.Tally.Clear(self.store) end

-- /drink pause: keep group messages from the group I'm in until I leave it (see Held).
-- Saved per character, so a /reload mid-dungeon keeps it.
function Controller:IsPaused() return self.store.paused == true end

function Controller:Pause()
  if self.store.paused then return "already" end
  if not inGroup(self.env.groupState()) then return "solo" end
  self.store.paused = true
  return "paused"
end

function Controller:Resume()
  if not self.store.paused then return false end
  self.store.paused = nil
  return true
end

-- Group changed (roster update, or a while after logging in): out of every group, the pause ends.
function Controller:OnGroupChanged()
  if self.store.paused and not inGroup(self.env.groupState()) then
    self.store.paused = nil
    self.env.print("|cff33ccffDrink|r: " .. (ns.localized and L("Group messages on") or "group messages back on (left the group)."))
  end
end

-- Ask a mage for water ----------------------------------------------------------
-- Only ever offers a button. Nothing is sent until the user clicks it (RequestWater).

function Controller:OfferMage(summary, drinks)
  local env = self.env
  if not self.p.mage.enabled or env.inCombatNow() then return end
  local name = env.findMage()
  if not name then return end
  local hasConjured = false
  for _, d in ipairs(drinks) do
    if d.conjured then hasConjured = true end
  end
  if not summary.low and (hasConjured or not self.p.mage.noConjured) then return end
  self.mageName = name
  self.mageToken = self.mageToken + 1
  local token = self.mageToken
  env.showMageButton(name)
  env.after(MAGE_SECONDS, function()
    if token == self.mageToken and self.mageName then self:HideMage() end
  end)
end

function Controller:HideMage()
  self.mageName = nil
  self.env.hideMageButton()
end

-- The click on the "ask a mage" button.
function Controller:RequestWater()
  local env, m = self.env, self.p.mage
  local name = self.mageName
  if not name then return end
  local msg = string.gsub(m.template, "|", "||")
  local channel = m.channel == "GROUP" and Logic.PickChannel("AUTO", env.groupState()) or nil
  if env.chatLocked() then
    env.print("[Drink] (" .. L("chat locked") .. ") " .. msg)
  elseif channel then
    env.sendChat(self:Outgoing(msg), channel)
  else
    env.sendWhisper(self:Outgoing(msg), name)
  end
  self:HideMage()
end

-- Drinking --------------------------------------------------------------------

-- Printed to my own chat on every drink start: time to full and drinks needed, with regen.
function Controller:PrintDrinkStats(pct, hidden)
  local env, rec = self.env, self.lastRec
  if not self.p.recommend.stats or not rec then return end
  local max = env.getMaxMana()
  if not max then return end
  -- Regen from before I sat: while seated the game's regen already includes the drink.
  local regen = self.lastRegen
  if pct then
    local st = ns.Drinks.FillStats(rec, max * (100 - pct) / 100, regen)
    if not st then return end
    if ns.localized then
      env.print("[Drink] " .. rec.name .. " ×" .. st.drinks .. " · " .. L("Full") .. " ~" .. st.seconds .. "s")
    elseif st.drinks <= 1 then
      env.print("[Drink] " .. rec.name .. ": full in ~" .. st.seconds .. "s")
    else
      env.print("[Drink] " .. rec.name .. ": " .. st.drinks .. " drinks to fill (~" .. st.seconds .. "s)")
    end
  elseif hidden then
    env.printHiddenStats(rec, max, regen) -- the game does the maths on the hidden amount
  end
end

-- While I'm sitting: alert once if the group goes from calm into combat (and tally it).
function Controller:WatchForPull()
  local env = self.env
  local alert = self.p.alert.pullWhileDrinking
  if not (alert or self:Run()) or not inGroup(env.groupState()) then return end
  local token = self.drinkToken
  -- groupInCombat() may be nil (hidden by the game): unknown is neither calm nor a pull.
  local seenCalm = env.groupInCombat() == false -- still finishing the last fight is not a new pull
  local function poll()
    if token ~= self.drinkToken or not self.drinking or env.inCombatNow() then return end
    local fighting = env.groupInCombat()
    if fighting == false then
      seenCalm = true
    elseif fighting == true and seenCalm then
      if self.drinkStartedAt then self:CountPull() end
      if alert then env.showPullAlert() end
      return
    end
    env.after(POLL_INTERVAL, poll)
  end
  env.after(POLL_INTERVAL, poll)
end

-- "Ready" when I stand up: once per break, only after an announced drink, and never while
-- I or anyone in the group is in combat.
function Controller:MaybeReady()
  local env, r = self.env, self.p.ready
  if not r.enabled or not self.announcedThisBreak or self.readyThisBreak then return end
  if env.inCombatNow() or env.groupInCombat() ~= false then return end -- unknown counts as fighting
  local pct = env.getManaPct()
  if pct then
    -- Ready goes where this break's Drinking went: never to a group that didn't see Drinking.
    if pct >= r.atLeast and self:Post(Logic.FormatMessage(r.template, pct), r.channel, r.soloLocal, self.drinkHeld) then
      self.readyThisBreak = true
    end
  elseif env.manaHidden() then
    if not env.lowManaConfirmed()
      and self:PostHidden(r.template, r.channel, r.soloLocal, "Ready", false, self.drinkHeld) then
      self.readyThisBreak = true
    end
  end
end

function Controller:OnAuraChanged()
  local env = self.env
  if env.inCombatNow() then return end -- nobody drinks in combat; skip the scan (raid aura spam)
  local drinking, ends = env.isDrinking() -- ends: when the buff runs out, where the game says
  if drinking == nil then return end -- the game is hiding my buffs: keep what I last knew
  if self.drinking == nil then
    self.drinking = drinking and true or false
    self.drinkEnds = drinking and ends or nil
    return
  end
  if drinking and not self.drinking then
    self.drinking = true
    self.drinkEnds = ends
    self.lastFYI = nil
    self.drinkToken = self.drinkToken + 1
    env.hideAlert()
    env.hideDrinkButton() -- drank from the action bar (or the button): the button's job is done
    local an = self.p.announce
    local pct = env.getManaPct()
    local hidden = pct == nil and env.manaHidden()
    if pct ~= 100 then -- at full mana it's food, not a drink
      self:CountDrink()
      self.drinkStartedAt = env.now()
    end
    if an.enabled and not self.announcedThisBreak then -- a 2nd drink in the same break stays quiet
      local posted, held
      if hidden then
        posted, held = self:PostHidden(an.template, an.channel, an.soloLocal, "Drinking", true)
      -- Never at 100%: stat food / feasts named "Food & Drink" would otherwise spam the raid.
      elseif pct and pct < 100 and (an.below >= 100 or pct < an.below) then
        posted, held = self:Post(Logic.FormatMessage(an.template, pct), an.channel, an.soloLocal)
      end
      if posted then
        self.announcedAt = env.now()
        self.announcedThisBreak = true
        self.drinkHeld = held
      end
    end
    self:WatchForPull() -- before the stats, so nothing there can stop the watcher
    if pct ~= 100 and self.p.alert.progress and env.progress then
      env.progress(self.lastRec, self.lastRegen)
    end
    self:PrintDrinkStats(pct, hidden)
  elseif drinking then
    -- Still drinking, but the buff now runs out later: another drink went down.
    if ends and self.drinkEnds and ends > self.drinkEnds + 0.5 and self.drinkStartedAt then
      self:CountDrink()
    end
    self.drinkEnds = ends or self.drinkEnds
  elseif not drinking then
    local was = self.drinking
    self.drinking = false
    if was then
      if env.stopProgress then env.stopProgress() end
      local token, gen = self.drinkToken, self.gen
      local buttonToken = self.buttonToken
      if self.lastRec then
        env.after(REFILL_GRACE, function()
          if token == self.drinkToken and buttonToken == self.buttonToken then
            self.lastRec, self.lastRegen = nil, nil
          end
        end)
      end
      self:StopDrinkClock()
      -- The buff ending isn't standing up (a drink can run out while seated): wait a moment;
      -- a second drink or a pull cancels it.
      env.after(READY_GRACE, function()
        if token == self.drinkToken and gen == self.gen and not self.drinking then self:MaybeReady() end
      end)
    end
  end
end

-- What others see: the message with my chat prefix in front.
function Controller:Outgoing(msg)
  return Logic.WithPrefix(self.p.chatPrefix, msg)
end

-- Why group messages are kept from the group right now, or nil: "paused" (/drink pause),
-- or "outside a dungeon" (only announce in dungeons and raids).
function Controller:Held()
  if self.store.paused then return "paused" end
  if self.p.instanceOnly and self.instanceType ~= "party" and self.instanceType ~= "raid" then
    return "outside a dungeon"
  end
  return nil
end

-- Where a message goes: channel, solo, held. A held message is handled as if I were solo.
-- held: a reason to use in place of Held() (Ready follows its Drinking).
function Controller:Route(mode, held)
  local state = self.env.groupState() or {}
  local channel = Logic.PickChannel(mode, state)
  local solo = not (state.instance or state.raid or state.party)
  if channel then
    held = held or self:Held()
    if held then return nil, true, held end
  end
  return channel, solo, nil
end

-- soloLocal: when not in any group, show the message in my own chat window instead (never sent).
-- Returns posted, held (the reason it was kept from the group, if it was).
function Controller:Post(msg, mode, soloLocal, held)
  local env = self.env
  local channel, solo
  channel, solo, held = self:Route(mode, held)
  if not channel and not (solo and soloLocal) then return false, held end
  local now = env.now()
  if self.lastPost and now - self.lastPost < self.p.dedupSeconds then return false, held end
  self.lastPost = now
  if not channel then
    env.print("[Drink] " .. (held and ("(" .. L(held) .. ") ") or "") .. msg)
  elseif env.chatLocked() then
    env.print("[Drink] (" .. L("chat locked") .. ") " .. msg)
  else
    env.sendChat(self:Outgoing(msg), channel)
  end
  return true, held
end

-- Hidden mana: the group gets the message without the number (secret values can't be sent).
-- fallback: what to send if the template is nothing but the number.
-- echoLocal: also show me the full line with the real %, drawn by the game (always when solo).
function Controller:PostHidden(template, mode, soloLocal, fallback, echoLocal, held)
  local env = self.env
  local channel, solo
  channel, solo, held = self:Route(mode, held)
  if not channel and not (solo and soloLocal) then return false, held end
  local now = env.now()
  if self.lastPost and now - self.lastPost < self.p.dedupSeconds then return false, held end
  self.lastPost = now
  if channel then
    local msg = Logic.WithoutNumber(template, fallback or "Drinking")
    if env.chatLocked() then
      env.print("[Drink] (" .. L("chat locked") .. ") " .. msg)
    else
      env.sendChat(self:Outgoing(msg), channel)
    end
  end
  if echoLocal or not channel then
    env.printHidden(held and ("(" .. L(held) .. ") " .. template) or template)
  end
  return true, held
end

function Controller:Preview(kind)
  local env = self.env
  if kind == "announce" or kind == "report" or kind == "ready" then
    local pct = env.getManaPct() or (kind == "ready" and 90 or 42)
    env.print("[Drink] " .. (ns.localized and L("Test") or "would send") .. ": " .. self:Outgoing(Logic.FormatMessage(self.p[kind].template, pct)))
    return true
  end
  if kind == "drink" then
    if not self:ShowRecommendation() then
      -- At full mana there's nothing to refill, which isn't the same as having no drink.
      local full = env.getManaPct() == 100
      env.print("[Drink] " .. (full and L("Mana is full, nothing to recommend.") or L("No usable drink to recommend.")))
    end
    return true
  end
  if kind == "stock" then
    self:StockCheck()
    return true
  end
  if SAMPLE_PCT[kind] or kind == "unknown" then
    env.showAlert(kind, SAMPLE_PCT[kind])
    return true
  end
  return false
end

