-- Options panel (AceConfig) and /drink slash commands.
local ADDON, ns = ...

local L = ns.L or function(s) return s end

local function shared()
  return LibStub and LibStub("LibSharedMedia-3.0", true)
end

function ns.Media(kind, key)
  if key == "numbers" and NumberFontNormal then return NumberFontNormal:GetFont() end
  if not key or key:sub(1, 4) ~= "lsm:" then return end
  local lib = shared()
  if lib then return lib:Fetch(kind, key:sub(5), true) end
end

local function mediaChoices(kind)
  local choices = { default = L("Default") }
  if kind == "font" then choices.numbers = L("Number font") end
  if kind == "sound" then
    choices.heads, choices.low, choices.critical = L("Chime"), L("Ready check"), L("Raid warning")
  end
  local lib = shared()
  if lib then
    for name in pairs(lib:HashTable(kind)) do choices["lsm:" .. name] = name end
  end
  return choices
end

local function preset(p, mode)
  if mode == "custom" and not p.beforePreset then return end
  -- Snapshot just the fields touched by presets, once across consecutive switches.
  local saved = { instanceOnly = p.instanceOnly }
  if mode == "custom" then
    p.instanceOnly = p.beforePreset.instanceOnly
  else
    p.instanceOnly = true
  end
  local function apply(section, key, value)
    saved[section] = saved[section] or {}
    local target = p[section] or p.tiers[section]
    saved[section][key] = target[key]
    if mode == "custom" then
      local previous = p.beforePreset[section]
      if previous and previous[key] ~= nil then target[key] = previous[key] end
    else
      target[key] = value
    end
  end
  apply("alert", "enabled", true)
  apply("alert", "smart", mode ~= "solo")
  apply("alert", "progress", mode ~= "minimal")
  apply("alert", "onlyInGroup", false)
  apply("alert", "readySound", false)
  apply("recommend", "enabled", true)
  apply("stock", "enabled", mode ~= "minimal")
  apply("recommend", "stats", mode ~= "minimal")
  apply("report", "enabled", false)
  for _, key in ipairs({ "announce", "ready" }) do
    apply(key, "enabled", mode == "healer")
    apply(key, "channel", "AUTO")
  end
  for _, key in ipairs({ "fyi", "heads", "low", "critical" }) do
    apply(key, "enabled", mode ~= "minimal" or key == "low" or key == "critical")
    if key ~= "fyi" then apply(key, "sound", mode ~= "solo") end
  end
  apply("fyi", "cue", mode == "solo" and "default" or p.tiers.fyi.cue)
  apply("critical", "flash", mode ~= "solo")
  if mode == "custom" then p.beforePreset = nil
  elseif not p.beforePreset then p.beforePreset = saved end
end

local CHANNELS = {
  AUTO = "Auto",
  INSTANCE_CHAT = "Instance",
  RAID = "Raid",
  PARTY = "Party",
  OFF = "Off",
}

local AUTO_DESC = "Auto: instance chat, else raid, else party."

local TIER_LABEL = { fyi = "FYI", heads = "Heads-up", low = "Low", critical = "CRITICAL" }

local function preview(kind)
  local ctrl = ns.ctrl and ns.ctrl()
  if ctrl then return ctrl:Preview(kind) end
end

local function chat(msg)
  if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage(msg) end
end

function ns.BuildOptions(getProfile)
  local order = 0
  local function nextOrder() order = order + 1; return order end

  local function read(path)
    local t = getProfile()
    for _, k in ipairs(path) do t = t[k] end
    return t
  end

  local function write(path, v)
    local t = getProfile()
    for i = 1, #path - 1 do t = t[path[i]] end
    t[path[#path]] = v
  end

  -- Build a leaf bound to a profile path. `after` runs once the value is stored.
  local function opt(kind, path, name, extra, after)
    local o = {
      type = kind, name = name, arg = path, order = nextOrder(),
      get = function() return read(path) end,
      set = function(_, v) write(path, v); if after then after(v) end end,
    }
    for k, v in pairs(extra or {}) do o[k] = v end
    return o
  end

  local function relayout() if ns.Alert and ns.Alert.ApplyLayout then ns.Alert.ApplyLayout() end end

  local function cutoff(key, name, extraDesc)
    return opt("range", { "cutoffs", key }, name, {
      min = 1, max = 99, step = 1,
      desc = "Mana % at or above which this tier applies." .. (extraDesc and (" " .. extraDesc) or ""),
      validate = function(_, v)
        local c = getProfile().cutoffs
        local fyi, heads, low = c.fyi, c.heads, c.low
        if key == "fyi" then fyi = v elseif key == "heads" then heads = v else low = v end
        if fyi > heads and heads > low then return true end
        return L("Cutoffs must stay in order: FYI > Heads-up > Low.")
      end,
    })
  end

  local function action(name, fn)
    return { type = "execute", name = name, order = nextOrder(), width = "double", func = fn }
  end

  local function tierGroup(key)
    local g = {
      type = "group", inline = true, name = TIER_LABEL[key], order = nextOrder(),
      args = {
        enabled = opt("toggle", { "tiers", key, "enabled" }, "Enabled"),
        duration = opt("range", { "tiers", key, "duration" }, "Seconds on screen", { min = 1, max = 15, step = 1 }),
        size = opt("range", { "tiers", key, "size" }, "Font size", { min = 12, max = 72, step = 1 }),
        font = opt("select", { "tiers", key, "font" }, "Font", { width = "double", values = function() return mediaChoices("font") end }),
        text = opt("input", { "tiers", key, "text" }, "Alert text",
          { width = "full", desc = "%m is replaced with your mana %. Leave it empty to go back to the default." }),
        test ={ type = "execute", name = "Test", order = nextOrder(), func = function() preview(key) end },
      },
    }
    g.args.cue = opt("select", { "tiers", key, "cue" }, "Sound",
      { width = "double", values = function() return mediaChoices("sound") end })
    if key ~= "fyi" then
      g.args.sound = opt("toggle", { "tiers", key, "sound" }, "Play sound")
    end
    if key == "critical" then
      g.args.intensity = opt("range", { "alert", "intensity" }, "Flash intensity", { min = 0, max = 1, step = 0.05, isPercent = true })
      g.args.flash = opt("toggle", { "tiers", "critical", "flash" }, "Red screen-edge flash")
    end
    return g
  end

  -- One lock for the alert and the drink button; shown on both tabs.
  local function lockOption()
    return opt("toggle", { "alert", "locked" }, "Lock alert and drink button",
      { width = "full", desc = "Untick to drag the alert and the drink button (drag the button's corner to resize it). The game's Edit Mode also unlocks them while it's open." },
      function(v) if ns.Alert and ns.Alert.SetLocked then ns.Alert.SetLocked(v) end end)
  end

  local function chatGroup(key, name, extra)
    local g = {
      type = "group", inline = true, name = name, order = nextOrder(),
      args = {
        enabled = opt("toggle", { key, "enabled" }, "Enabled"),
        channel = opt("select", { key, "channel" }, "Channel", { values = CHANNELS, desc = AUTO_DESC }),
        soloLocal = opt("toggle", { key, "soloLocal" }, "Solo: only I see it",
          { desc = "Not in a group: print the message in your own chat window. Nothing is sent." }),
        below = opt("range", { key, "below" }, "Only when mana is below %",
          { min = 1, max = 100, step = 1, desc = "100 = always." }),
        template = opt("input", { key, "template" }, "Message", { width = "full", desc = "%m is replaced with your mana %." }),
        test = { type = "execute", name = "Preview (prints locally)", order = nextOrder(),
                 func = function() preview(key) end },
      },
    }
    -- Extras were built before the group's own settings; put them after.
    for k, v in pairs(extra or {}) do v.order = nextOrder(); g.args[k] = v end
    return g
  end

  return {
    type = "group", name = "Drink", childGroups = "tab",
    args = {
      alert = {
        type = "group", name = "Alert", order = nextOrder(),
        args = {
          presets = { type = "group", inline = true, name = "Presets", order = nextOrder(), args = {
            minimal = action("Minimal", function() preset(getProfile(), "minimal") end),
            healer = action("Dungeon Healer", function() preset(getProfile(), "healer") end),
            solo = action("Solo Leveling", function() preset(getProfile(), "solo") end),
            custom = action("Restore custom", function() preset(getProfile(), "custom") end),
          } },
          demo = action("Preview full experience", function()
            if ns.CloseOptions then ns.CloseOptions() end
            ns.Panels.Preview()
          end),
          reset = action("Reset positions", function()
            local p = getProfile()
            p.alert.point = { "CENTER", "CENTER", 0, 180 }
            p.button.point = { "CENTER", "CENTER", 0, 110 }
            relayout()
            ns.DrinkButton.ApplyLayout()
          end),
          progress = opt("toggle", { "alert", "progress" }, "Drinking progress"),
          readySound = opt("toggle", { "alert", "readySound" }, "Chime when ready"),
          smart = opt("toggle", { "alert", "smart" }, "Quiet solo and repeated reminders", { width = "full" }),
          predict = opt("toggle", { "alert", "predict" }, "Estimate pulls remaining", { width = "full" }),
          compact = opt("toggle", { "alert", "compact" }, "Icon only"),
          enabled = opt("toggle", { "alert", "enabled" }, "Show alert when combat ends", { width = "full" }),
          minFightSeconds = opt("range", { "alert", "minFightSeconds" }, "Skip fights under (sec)",
            { min = 0, max = 30, step = 1, desc = "Fights shorter than this don't trigger an alert." }),
          skipAtFull = opt("toggle", { "alert", "skipAtFull" }, "No alert at 100% mana"),
          onlyInGroup = opt("toggle", { "alert", "onlyInGroup" }, "Only when in a group"),
          skipInPvP = opt("toggle", { "alert", "skipInPvP" }, "No alerts in battlegrounds or arenas",
            { width = "full", desc = "The drink button after a fight still shows. To keep Drinking and Ready out of battleground chat, see Only announce in dungeons and raids under Announcements." }),
          waitForGroup = opt("toggle", { "alert", "waitForGroup" }, "Wait until the whole group is out of combat",
            { width = "full" }),
          waitTimeout = opt("range", { "alert", "waitTimeout" }, "Give up waiting after (sec)",
            { min = 10, max = 180, step = 5 }),
          locked = lockOption(),
          pullWhileDrinking = opt("toggle", { "alert", "pullWhileDrinking" }, "Warn me if the group pulls while I'm drinking",
            { width = "full" }),
          lowOnlyOffResource = opt("toggle", { "alert", "lowOnlyOffResource" }, "In bear or cat form, only alert when mana is low",
            { width = "full", desc = "Applies whenever mana isn't what you're fighting with: druid forms, or specs like shadow and elemental on Retail. You're only alerted at Low or Critical, and the stock check on entering a dungeon is skipped." }),
          scale = opt("range", { "alert", "scale" }, "Alert scale", { min = 0.5, max = 2, step = 0.05 }, relayout),
        },
      },
      tiers = {
        type = "group", name = "Tiers", order = nextOrder(),
        args = {
          fyiCut = cutoff("fyi", "FYI at or above %"),
          headsCut = cutoff("heads", "Heads-up at or above %"),
          lowCut = cutoff("low", "Low at or above %", "Below this is CRITICAL."),
          fyi = tierGroup("fyi"),
          heads = tierGroup("heads"),
          low = tierGroup("low"),
          critical = tierGroup("critical"),
        },
      },
      chat = {
        type = "group", name = "Announcements", order = nextOrder(),
        args = {
          chatPrefix = opt("input", { "chatPrefix" }, "Prefix for messages others see",
            { desc = "Put in front of everything Drink sends to group chat or whispers, followed by a space. Leave it empty for no prefix. Messages only you see are unchanged." }),
          instanceOnly = opt("toggle", { "instanceOnly" }, "Only announce in dungeons and raids",
            { width = "full", desc = "Outside a dungeon or raid, Drinking, Ready and the mana report are handled as if you were solo: each follows its \"Solo: only I see it\" box. Battlegrounds and arenas count as outside. To quiet just the group you're in, type /drink pause." }),
          announce = chatGroup("announce", "When I start drinking", {
            auraNames = opt("input", { "announce", "auraNames" }, "Drink buff names (one per line)",
              { multiline = 4, width = "full" },
              function() if ns.RefreshAuraNames then ns.RefreshAuraNames() end end),
          }),
          report = chatGroup("report", "End-of-fight mana report"),
          ready = {
            type = "group", inline = true, name = "Ready when I stand up", order = nextOrder(),
            args = {
              enabled = opt("toggle", { "ready", "enabled" }, "Enabled",
                { desc = "Once per break, after a drink that was announced. Never while you or anyone in the group is in combat." }),
              channel = opt("select", { "ready", "channel" }, "Channel", { values = CHANNELS, desc = AUTO_DESC }),
              soloLocal = opt("toggle", { "ready", "soloLocal" }, "Solo: only I see it",
                { desc = "Not in a group: print the message in your own chat window. Nothing is sent." }),
              atLeast = opt("range", { "ready", "atLeast" }, "Only at this mana % or more", { min = 1, max = 100, step = 1 }),
              template = opt("input", { "ready", "template" }, "Message", { width = "full", desc = "%m is replaced with your mana %." }),
              test = { type = "execute", name = "Preview (prints locally)", order = nextOrder(),
                       func = function() preview("ready") end },
            },
          },
          dedupSeconds = opt("range", { "dedupSeconds" }, "Min seconds between posts",
            { min = 0, max = 30, step = 1, desc = "Prevents the report and the drinking message double-posting." }),
        },
      },
      drinks = {
        type = "group", name = "Drinks", order = nextOrder(),
        args = {
          recommend = {
            type = "group", inline = true, name = "Drink recommendation", order = nextOrder(),
            args = {
              enabled = opt("toggle", { "recommend", "enabled" }, "Recommend a drink after combat", { width = "full" }),
              below = opt("range", { "recommend", "below" }, "Only when mana is below %",
                { min = 1, max = 100, step = 1, desc = "100 = always." }),
              seconds = opt("range", { "recommend", "seconds" }, "Button visible for (sec)",
                { min = 2, max = 30, step = 1, desc = "The button hides sooner if you start drinking or enter combat." }),
              favorite = opt("input", { "recommend", "favorite" }, "Favorite drink (name or item ID)", { width = "full" }),
              preferConjured = opt("toggle", { "recommend", "preferConjured" }, "Prefer mage water", { width = "full" }),
              useDowntime = opt("toggle", { "recommend", "useDowntime" }, "Factor in time between pulls",
                { width = "full", desc = "Learns how long you usually get between pulls in this zone, so a long drink you won't finish counts for less." }),
              stats = opt("toggle", { "recommend", "stats" }, "When I start drinking, tell me how long it takes",
                { width = "full", desc = "Prints time to full and drinks needed (with natural regen) in your own chat. Assumes the recommended drink." }),
              downtimeInfo = {
                type = "description", order = nextOrder(), width = "full",
                name = function()
                  local c = ns.ctrl and ns.ctrl()
                  local info = c and c:DowntimeInfo()
                  if ns.localized then
                    local gap = info and info.estimate
                    return L("Between pulls") .. " · " .. (gap and ("~" .. math.floor(gap + 0.5) .. "s") or ((info and info.count or 0) .. "/3"))
                  end
                  if not info or not info.estimate then
                    return string.format("Time between pulls: learning (%d of 3 pulls seen in this zone)", info and info.count or 0)
                  end
                  return string.format("Time between pulls: ~%ds (last %d pulls)", math.floor(info.estimate + 0.5), info.count)
                end,
              },
              size = opt("range", { "button", "size" }, "Button size", { min = 24, max = 96, step = 1 },
                function() if ns.DrinkButton then ns.DrinkButton.ApplyLayout() end end),
              locked = lockOption(),
              overrides = opt("input", { "recommend", "overrides" }, "Manual drink values (name or item ID = mana[, seconds])",
                { multiline = 4, width = "full",
                  desc = "For drinks the tooltip reader doesn't recognize, or to correct one. Example: Morning Glory Dew = 2934, 27" },
                function() if ns.RefreshOverrides then ns.RefreshOverrides() end end),
              test = { type = "execute", name = "Test recommendation", order = nextOrder(),
                       func = function() preview("drink") end },
            },
          },
          mage = {
            type = "group", inline = true, name = "Ask a mage for water", order = nextOrder(),
            args = {
              enabled = opt("toggle", { "mage", "enabled" }, "Offer a button when stock is low",
                { width = "full", desc = "Shown with the stock check when a mage is in your group. Nothing is sent until you click it." }),
              noConjured = opt("toggle", { "mage", "noConjured" }, "Also offer if I have no mage water", { width = "full" }),
              channel = opt("select", { "mage", "channel" }, "Ask by",
                { values = { WHISPER = "Whisper to the mage", GROUP = "Group chat" } }),
              template = opt("input", { "mage", "template" }, "Message", { width = "full" }),
            },
          },
          stock = {
            type = "group", inline = true, name = "Stock check when entering a dungeon or raid", order = nextOrder(),
            args = {
              enabled = opt("toggle", { "stock", "enabled" }, "Enabled"),
              vendor = opt("toggle", { "stock", "vendor" }, "Remind me at vendors", { width = "full" }),
              threshold = opt("range", { "stock", "threshold" }, "Warn below N drinks",
                { min = 1, max = 200, step = 1, desc = "STOCK UP when you have fewer drinks than this." }),
              midRun = opt("toggle", { "stock", "midRun" }, "Also warn once if I drop below it during the run", { width = "full" }),
              learn = opt("toggle", { "stock", "learn" }, "In a dungeon I've run before, go by what it took",
                { width = "full", desc = "Compares your drinks with the most a recent run there used (less what this run has used so far), in place of the fixed number. Needs the run tally below." }),
              test = { type = "execute", name = "Check stock now", order = nextOrder(),
                       func = function() preview("stock") end },
            },
          },
          tally = {
            type = "group", inline = true, name = "Dungeon run tally", order = nextOrder(),
            args = {
              enabled = opt("toggle", { "tally", "enabled" }, "Keep a tally of each dungeon or raid run",
                { width = "full", desc = "Counts drinks used, time spent drinking and pulls that cut a drink short. Saved for this character only; the last 5 runs of each dungeon are kept." }),
              expanded = opt("toggle", { "tally", "expanded" }, "Open summary when I leave", { width = "full" }),
              summary = opt("toggle", { "tally", "summary" }, "Print the tally when I leave", { width = "full" }),
              show = { type = "execute", name = "Show recent runs", order = nextOrder(),
                       desc = "Same as /drink runs. /drink runs clear forgets them.",
                       func = function() ns.HandleSlash("runs", chat) end },
            },
          },
        },
      },
    },
  }
end

local PREFIX = "|cff33ccffDrink|r: "
local USAGE = PREFIX .. "/drink, /drink test <fyi, heads, low, critical, unknown, announce, report, ready, drink>, /drink stock, /drink runs, /drink pause, /drink resume, /drink lock, /drink unlock, /drink bug, /drink debug"

-- Returns nothing; `say` prints user-facing messages.
function ns.HandleSlash(input, say)
  local function feedback(english, key, suffix)
    say(PREFIX .. (ns.localized and (L(key) .. (suffix or "")) or english))
  end
  local cmd, arg = (input or ""):lower():match("^%s*(%S*)%s*(%S*)")
  if cmd == "" then
    if ns.OpenOptions then ns.OpenOptions() end
  elseif cmd == "test" then
    local ctrl = ns.ctrl and ns.ctrl()
    if not (ctrl and ctrl:Preview(arg)) then say(USAGE) end
  elseif cmd == "debug" then
    if ns.ToggleDebug then ns.ToggleDebug() end
  elseif cmd == "stock" then
    local ctrl = ns.ctrl and ns.ctrl()
    if ctrl then ctrl:Preview("stock") end
  elseif cmd == "runs" then
    local ctrl = ns.ctrl and ns.ctrl()
    if not ctrl then return end
    if arg == "clear" then
      ctrl:ForgetRuns()
      feedback("saved dungeon runs forgotten.", "History cleared")
      return
    end
    if ns.Panels and ns.Panels.History and arg ~= "chat" then
      ns.Panels.History(ctrl.store)
      return
    end
    local lines = ctrl:RunLines()
    if #lines == 0 then
      feedback("No dungeon runs recorded on this character yet.", "No runs yet")
      return
    end
    feedback("dungeon runs on this character", "Recent runs")
    for _, line in ipairs(lines) do say(line) end
  elseif cmd == "pause" then
    local ctrl = ns.ctrl and ns.ctrl()
    if not ctrl then return end
    local result = ctrl:Pause()
    if result == "paused" then
      feedback("group messages paused until you leave this group (/drink resume).", "Group messages paused", " · /drink resume")
    elseif result == "solo" then
      feedback("not in a group, nothing to pause.", "Not in a group")
    else
      feedback("already paused (/drink resume).", "Group messages paused", " · /drink resume")
    end
  elseif cmd == "resume" then
    local ctrl = ns.ctrl and ns.ctrl()
    if not ctrl then return end
    feedback(ctrl:Resume() and "group messages back on." or "not paused.", "Group messages on")
  elseif cmd == "bug" then
    -- Error reports come from the Snag addon now (## X-Snag in Drink.toc).
    if SlashCmdList and SlashCmdList.SNAG then
      feedback("Bug reports moved to Snag: type /snag.", "Help", " · /snag")
    else
      feedback("Install Snag to send bug reports.", "Install Snag")
    end
  elseif cmd == "lock" or cmd == "unlock" then
    if ns.Alert then ns.Alert.SetLocked(cmd == "lock") end
    if ns.NotifyOptionsChanged then ns.NotifyOptionsChanged() end
  else
    say(USAGE)
  end
end

-- Called from Drink.lua OnInitialize (in game only).
function ns.SetupOptions(addon)
  local options = ns.BuildOptions(function() return addon.db.profile end)
  if ns.TranslateOptions then ns.TranslateOptions(options) end
  options.args.profiles = LibStub("AceDBOptions-3.0"):GetOptionsTable(addon.db)
  options.args.profiles.order = 100
  LibStub("AceConfig-3.0"):RegisterOptionsTable(ADDON, options)
  local dialog = LibStub("AceConfigDialog-3.0")
  dialog:AddToBlizOptions(ADDON, "Drink")
  dialog:SetDefaultSize(ADDON, 640, 560)
  ns.CloseOptions = function() dialog:Close(ADDON) end
  ns.OpenOptions = function() dialog:Open(ADDON) end
  ns.NotifyOptionsChanged = function() LibStub("AceConfigRegistry-3.0"):NotifyChange(ADDON) end
  local function onSlash(input)
    ns.HandleSlash(input, function(m) DEFAULT_CHAT_FRAME:AddMessage(m) end)
  end
  addon:RegisterChatCommand("drink", onSlash)
  addon:RegisterChatCommand("drinkalert", onSlash) -- fallback in case a client resolves the /drink emote first
end
