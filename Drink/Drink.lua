-- Ace3 glue: wires game events and the real env into the Controller.
local ADDON, ns = ...
local Compat = ns.Compat
local L = ns.L or function(s) return s end

local Drink = LibStub("AceAddon-3.0"):NewAddon(ADDON, "AceConsole-3.0", "AceEvent-3.0")
ns.addon = Drink

local ctrl, env, nameSet, overrideSet = nil, nil, {}, {}

function ns.ctrl() return ctrl end

-- Key Bindings menu entry (see Bindings.xml): clicks the secure drink button, which keeps
-- the last recommended drink even after it has faded.
_G.BINDING_HEADER_DRINK = "Drink"
_G["BINDING_NAME_CLICK DrinkUseButton:LeftButton"] = L("Use recommended drink")

-- /drink debug: log when mana is readable and which addon restrictions are active (session only).
local debugOn = false
local function debugLog(what)
  if debugOn and Compat.ManaDebugLine then
    print("|cff33ccff[Drink debug]|r " .. what .. ": " .. Compat.ManaDebugLine())
  end
end

function ns.ToggleDebug()
  debugOn = not debugOn
  print("|cff33ccff[Drink debug]|r " .. (debugOn and "on (until /reload or /drink debug)" or "off"))
  debugLog("now")
end

local function debugAfterCombat()
  if not debugOn or not (C_Timer and C_Timer.After) then return end
  for _, s in ipairs({ 1, 3, 10, 30 }) do
    C_Timer.After(s, function() debugLog("combat ended +" .. s .. "s") end)
  end
end

function ns.RefreshOverrides()
  overrideSet = ns.Drinks.ParseOverrides(Drink.db.profile.recommend.overrides)
end

function ns.RefreshAuraNames()
  nameSet = ns.Logic.ParseNames(Drink.db.profile.announce.auraNames)
end

local function buildEnv()
  return {
    now = function() return GetTime() end,
    wallTime = function() return time() end, -- real-world seconds: still meaningful after /reload
    after = function(delay, fn) C_Timer.After(delay, fn) end,
    getManaPct = Compat.GetManaPercent,
    manaHidden = function() return Compat.ManaHidden and Compat.ManaHidden() or false end,
    -- "Low" here means below the Critical cutoff, as near as my spell costs allow.
    lowManaConfirmed = function()
      return Compat.LowManaConfirmed and Compat.LowManaConfirmed(Drink.db.profile.cutoffs.low) or false
    end,
    manaIsActive = function() return not Compat.ManaIsActive or Compat.ManaIsActive() end,
    showAlertHidden = function(sound, lowOnly)
      if not (ns.Alert and ns.Alert.ShowHidden) then return end
      local p = Drink.db.profile
      local bands = ns.Logic.TierBands(p.cutoffs, p.tiers, p.alert.skipAtFull, lowOnly)
      ns.Alert.ShowHidden(Compat.HiddenManaView(bands), sound)
    end,
    printHidden = function(template) pcall(print, Compat.HiddenMessage(template)) end,
    hasMana = Compat.HasMana,
    inCombatNow = function() return InCombatLockdown() and true or false end,
    isDead = function() return UnitIsDeadOrGhost("player") and true or false end,
    isDrinking = function() return Compat.IsDrinking(nameSet) end,
    groupState = Compat.GroupState,
    groupInCombat = Compat.GroupInCombat,
    chatLocked = Compat.ChatLocked,
    sendChat = Compat.SendChat,
    print = function(msg) DEFAULT_CHAT_FRAME:AddMessage(msg) end,
    showAlert = function(tier, pct, pulls) if ns.Alert then ns.Alert.Show(tier, pct, pulls) end end,
    progress = function(rec, regen) ns.Panels.Start(rec, regen) end,
    stopProgress = function() ns.Panels.Stop() end,
    history = function(store, dungeon) ns.Panels.History(store, dungeon) end,
    hideAlert = function()
      if ns.Panels then ns.Panels.Stop() end
      if ns.Alert then ns.Alert.Hide() end
    end,
    getUsableDrinks = function() return Compat.ScanDrinks and Compat.ScanDrinks(overrideSet) or {} end,
    getDrinks = function() return Compat.ScanDrinks and Compat.ScanDrinks(overrideSet, true) or {} end,
    getMaxMana = function() return Compat.GetMaxMana and Compat.GetMaxMana() or nil end,
    showDrinkButton = function(drink, gap, regen, reason)
      return ns.DrinkButton and ns.DrinkButton.Show(drink, gap, regen, reason) or false
    end,
    hideDrinkButton = function() if ns.DrinkButton then ns.DrinkButton.Hide() end end,
    showStock = function(summary) if ns.Alert and ns.Alert.ShowStock then ns.Alert.ShowStock(summary) end end,
    getManaRegen = function() return Compat.GetManaRegen and Compat.GetManaRegen() or nil end,
    findMage = function() return Compat.FindMage and Compat.FindMage() or nil end,
    sendWhisper = function(msg, name) if Compat.SendWhisper then Compat.SendWhisper(msg, name) end end,
    showMageButton = function(name) if ns.Alert and ns.Alert.ShowMage then ns.Alert.ShowMage(name) end end,
    hideMageButton = function() if ns.Alert and ns.Alert.HideMage then ns.Alert.HideMage() end end,
    showPullAlert = function() if ns.Alert and ns.Alert.ShowPull then ns.Alert.ShowPull() end end,
    printHiddenStats = function(drink, maxMana, regen)
      if not Compat.HiddenStatsMessage then return end
      -- msg is a secret string: decide from the plain `ok` flag, never from msg itself.
      local ok, msg = Compat.HiddenStatsMessage(drink, maxMana, regen)
      if ok then pcall(print, msg) end
    end,
  }
end

-- (Re)build everything that depends on the active profile.
function Drink:Rebuild()
  if ns.Panels then ns.Panels.Stop() end
  ns.RefreshAuraNames()
  ns.RefreshOverrides()
  if ctrl then
    ctrl:SetProfile(self.db.profile)
  else
    ctrl = ns.Controller.New(self.db.profile, env, self.db.char)
  end
  if ns.Alert then ns.Alert.Init(self.db.profile) end
  if ns.DrinkButton then ns.DrinkButton.Init(self.db.profile) end
end

function Drink:OnInitialize()
  self.db = LibStub("AceDB-3.0"):New("DrinkDB", ns.defaults, true)
  self.db.RegisterCallback(self, "OnProfileChanged", "Rebuild")
  self.db.RegisterCallback(self, "OnProfileCopied", "Rebuild")
  self.db.RegisterCallback(self, "OnProfileReset", "Rebuild")
  env = buildEnv()
  self:Rebuild()
  if ns.SetupOptions then ns.SetupOptions(self) end
end

function Drink:OnEnable()
  self:RegisterEvent("MERCHANT_SHOW")
  self:RegisterEvent("PLAYER_REGEN_DISABLED")
  self:RegisterEvent("PLAYER_REGEN_ENABLED")
  self:RegisterEvent("UNIT_AURA")
  self:RegisterEvent("PLAYER_ENTERING_WORLD")
  self:RegisterEvent("ZONE_CHANGED_NEW_AREA")
  self:RegisterEvent("GROUP_ROSTER_UPDATE") -- /drink pause ends when I leave the group
  self:RegisterEvent("BAG_UPDATE_DELAYED") -- learn the drink buffs of what's in my bags
  if C_RestrictedActions then self:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED") end
  -- The game's Edit Mode also unlocks the alert and the drink button while it's open.
  if Compat.WatchEditMode then
    Compat.WatchEditMode(function(open)
      if ns.Alert and ns.Alert.EditMode then ns.Alert.EditMode(open) end
    end)
  end
end

function Drink:ADDON_RESTRICTION_STATE_CHANGED(_, rtype, state)
  debugLog("restriction " .. tostring(rtype) .. " -> " .. tostring(state))
end

function Drink:MERCHANT_SHOW()
  ctrl:Vendor()
end

function Drink:PLAYER_REGEN_DISABLED()
  debugLog("combat started")
  ctrl:OnCombatStart()
end
function Drink:PLAYER_REGEN_ENABLED()
  debugLog("combat ended")
  debugAfterCombat()
  if ns.DrinkButton then ns.DrinkButton.FlushPending() end
  ctrl:OnCombatEnd()
end

-- Scanning remembers each drink's buff (its spell ID and name in the game's language), so
-- IsDrinking knows it before I first drink. Fires at login once bags load, and after each change.
function Drink:BAG_UPDATE_DELAYED()
  if InCombatLockdown and InCombatLockdown() then return end
  if Compat.ScanDrinks then Compat.ScanDrinks(overrideSet) end
end

function Drink:UNIT_AURA(_, unit)
  if unit == "player" then ctrl:OnAuraChanged() end
end

-- Group info isn't settled the moment I log in: check a pause a little later (not on /reload),
-- and until then ignore roster updates, which can say "no group" before the group arrives.
local LOGIN_GROUP_CHECK = 5
local LOGIN_FEEDBACK_NOTE = 10 -- after the login chat spam
local groupSettled = false

-- Not in English: once per account, ask for word of anything that doesn't work (Feedback.lua).
local function feedbackNote()
  if InCombatLockdown and InCombatLockdown() then return end -- next login, then
  if ns.Feedback and GetLocale then ns.Feedback.ShowOnce(Drink.db.global, GetLocale(), print) end
end

function Drink:PLAYER_ENTERING_WORLD(_, isInitialLogin, isReloadingUi)
  if ns.Panels then ns.Panels.Stop() end
  ctrl:SyncDrinking()
  if isInitialLogin then
    groupSettled = false
    env.after(LOGIN_GROUP_CHECK, function()
      groupSettled = true
      ctrl:OnGroupChanged()
    end)
    env.after(LOGIN_FEEDBACK_NOTE, feedbackNote)
  elseif isReloadingUi then
    groupSettled = true
  end
  local _, instanceType = IsInInstance()
  ctrl:OnEnteringWorld(isReloadingUi and true or false, instanceType,
    Compat.InstanceName and Compat.InstanceName() or nil)
end

function Drink:ZONE_CHANGED_NEW_AREA() ctrl:OnZoneChanged() end

function Drink:GROUP_ROSTER_UPDATE()
  if groupSettled then ctrl:OnGroupChanged() end
end
