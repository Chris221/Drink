-- Non-secure feedback. The preview never changes the item bound to the real button.
local _, ns = ...
local L = ns.L
local Panels = {}
ns.Panels = Panels
local bar, history, preview

local function label(parent, y)
  local f = parent:CreateFontString(nil, "OVERLAY")
  f:SetPoint("CENTER", parent, "CENTER", 0, y)
  f:SetFont(STANDARD_TEXT_FONT, 14, "OUTLINE")
  return f
end

local function create()
  bar = CreateFrame("StatusBar", "DrinkProgress", UIParent)
  bar:SetFrameStrata("HIGH")
  bar:SetPoint("CENTER", DrinkAlertFrame, "CENTER")
  bar:SetSize(240, 20)
  bar:SetClampedToScreen(true)
  bar:SetMinMaxValues(0, 100)
  bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
  local bg = bar:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0.015, 0.025, 0.04, 0.85)
  bar.marker = bar:CreateTexture(nil, "ARTWORK")
  bar.marker:SetSize(2, 24)
  bar.marker:SetColorTexture(1, 0.85, 0.35, 1)
  bar.title, bar.percent, bar.detail = label(bar, 22), label(bar, 0), label(bar, -22)
  preview = CreateFrame("Frame", nil, UIParent)
  preview:SetFrameStrata("HIGH")
  preview:SetClampedToScreen(true)
  preview.icon = preview:CreateTexture(nil, "OVERLAY")
  preview.icon:SetAllPoints()
  preview:Hide()
  bar:Hide()
end

function Panels.Busy()
  return bar and (bar:IsShown() or preview:IsShown())
end

function Panels.Stop()
  if not bar then return end
  bar:SetScript("OnUpdate", nil)
  bar:Hide()
  preview:SetScript("OnUpdate", nil)
  preview:Hide()
end

local function estimate(rec, regen, max, delta, rate)
  if rate then return " ~" .. math.ceil(delta / rate) .. "s" end
  if not rec or not max then return "" end
  local stats = ns.Drinks.FillStats(rec, max * delta / 100, regen)
  return stats and (" ~" .. stats.seconds .. "s") or ""
end

function Panels.Start(rec, regen, demo)
  Panels.Stop()
  if not bar then create() end
  local ctrl = ns.ctrl()
  local p = ctrl.p
  local elapsed, tick, previous = 0, 0, nil
  local sounded, firstPct, rate = false, nil, nil
  local target = p.ready.atLeast
  local max = demo and 1000 or ns.Compat.GetMaxMana()
  bar:SetScale(p.alert.scale)
  bar.marker:ClearAllPoints()
  bar.marker:SetPoint("CENTER", bar, "LEFT", 240 * target / 100, 0)
  bar.title:SetText(L("Drinking") .. (rec and (" · " .. rec.name) or ""))
  local function refresh()
    local pct = demo and math.min(100, 25 + math.floor(elapsed * 15)) or ns.Compat.GetManaPercent()
    if not pct then
      bar:SetStatusBarColor(0.1, 0.5, 0.95)
      bar:SetValue(0)
      bar.marker:Hide()
      bar.percent:SetText(L("Drinking"))
      bar.detail:SetText("")
      if ns.Compat.ManaHidden() then
        local view = ns.Compat.HiddenManaView({})
        if view.hasPercent then
          pcall(bar.percent.SetFormattedText, bar.percent, "%d%%", view.percent)
          pcall(bar.SetValue, bar, view.percent)
        end
      end
      return
    end
    -- Manual drinks may differ from the suggestion. Prefer measured recovery once a few ticks arrive.
    firstPct = firstPct or pct
    if not demo and elapsed >= 5 and pct > firstPct then rate = (pct - firstPct) / elapsed end
    bar:SetValue(pct)
    bar.percent:SetText(pct .. "%")
    bar.marker:Show()
    local ready = pct >= target
    if ready then
      bar:SetStatusBarColor(0.15, 0.78, 0.43)
      if previous and previous < target and p.alert.readySound and not sounded then
        sounded = true
        PlaySound((SOUNDKIT and SOUNDKIT.TELL_MESSAGE) or 3081, "Master")
      end
    else
      bar:SetStatusBarColor(0.1, 0.5, 0.95)
    end
    previous = pct
    local status = ready and L("Ready") or (L("Ready") .. " " .. target .. "%" .. estimate(rec, regen, max, target - pct, rate))
    if pct == 100 then status = L("Full")
    elseif rec or rate then status = status .. "   ·   " .. L("Full") .. estimate(rec, regen, max, 100 - pct, rate) end
    bar.detail:SetText(status)
  end
  refresh()
  bar:SetScript("OnUpdate", function(_, dt)
    elapsed, tick = elapsed + dt, tick + dt
    if tick < 0.2 then return end
    tick = 0
    local finished = demo and elapsed >= 6 or not demo and (not ctrl.drinking or not p.alert.progress)
    if finished or ctrl.env.isDead() or ctrl.env.inCombatNow() then
      Panels.Stop()
    else
      refresh()
    end
  end)
  bar:Show()
end

function Panels.Preview()
  local ctrl = ns.ctrl()
  if ctrl.env.inCombatNow() or ctrl.drinking then return end
  Panels.Stop()
  ns.Alert.Show("low", 25)
  if not bar then create() end
  local rec = ctrl:Recommend()
  local sample = { name = rec and rec.name or L("Test"), mana = 750, seconds = 5 }
  preview.icon:SetTexture(rec and rec.icon or "Interface\\AddOns\\Drink\\Media\\icon")
  local pt = ctrl.p.button.point
  preview:ClearAllPoints()
  preview:SetPoint(pt[1], UIParent, pt[2], pt[3], pt[4])
  preview:SetSize(ctrl.p.button.size, ctrl.p.button.size)
  local elapsed = 0
  preview:SetScript("OnUpdate", function(_, dt)
    elapsed = elapsed + dt
    if elapsed >= 2 then
      ns.Alert.Hide()
      Panels.Start(sample, 0, true)
    end
  end)
  preview:Show()
end

local function row(gui, parent, text)
  local widget = gui:Create("Label")
  widget:SetFullWidth(true)
  widget:SetText(text)
  parent:AddChild(widget)
end

function Panels.History(store, only)
  if history then history:Hide() end
  local gui = LibStub("AceGUI-3.0")
  history = gui:Create("Frame")
  history:SetTitle("Drink · " .. L("Recent runs"))
  history:SetWidth(490)
  history:SetHeight(only and 300 or 450)
  history:SetLayout("Fill")
  history:SetCallback("OnClose", function(widget)
    history = nil
    gui:Release(widget)
  end)
  local scroll = gui:Create("ScrollFrame")
  scroll:SetLayout("List")
  history:AddChild(scroll)
  local names = {}
  for name, list in pairs(store.runs) do
    if #list > 0 and (not only or name == only) then table.insert(names, name) end
  end
  table.sort(names)
  if store.run and not only then row(gui, scroll, ns.Tally.RunLine(store.run.name, store.run)) end
  if #names == 0 and not store.run then row(gui, scroll, L("No runs yet")) end
  for _, name in ipairs(names) do
    local list, sum = store.runs[name], 0
    for _, r in ipairs(list) do sum = sum + r.drinks end
    row(gui, scroll, "|cffffcc44" .. name .. "|r   ·   " .. L("Average") .. string.format(" %.1f ", sum / #list) .. L("Drinks"))
    for i = #list, only and #list or 1, -1 do
      local r = list[i]
      local delta = list[i-1] and string.format(" (%+d)", r.drinks - list[i-1].drinks) or ""
      row(gui, scroll, date("%Y-%m-%d %H:%M", r.at) .. "   ·   " .. L("Drinks") .. " " .. r.drinks .. delta ..
        "   ·   " .. math.floor(r.seconds / 60) .. string.format(":%02d", r.seconds % 60))
      local breaks = r.breaks or r.drinks -- older records only counted items
      local avg = breaks > 0 and math.floor(r.seconds / breaks + 0.5) or 0
      row(gui, scroll, L("Interrupted") .. " " .. r.pulls .. "   ·   " .. L("Average") .. " " .. avg .. "s" ..
        (r.remaining and ("   ·   " .. L("Remaining") .. " " .. r.remaining) or ""))
    end
  end
end
