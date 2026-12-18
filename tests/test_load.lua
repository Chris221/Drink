-- Static checks: every addon file parses, the toc and embeds point at real files.
local function read(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a"); f:close(); return s
end

local function exists(path) return read(path) ~= nil end

local function tocFiles()
  local toc = read("Drink/Drink.toc")
  truthy(toc, "Drink/Drink.toc missing")
  local files, meta = {}, {}
  for line in toc:gmatch("[^\r\n]+") do
    local k, v = line:match("^##%s*([^:]+):%s*(.-)%s*$")
    if k then meta[k] = v
    elseif not line:match("^#") and line:match("%S") then
      files[#files + 1] = (line:gsub("\\", "/"):match("^%s*(.-)%s*$"))
    end
  end
  return files, meta
end

test("load: toc metadata", function()
  local _, meta = tocFiles()
  -- The nightly update-interface workflow bumps these numbers, so check the shape rather
  -- than exact versions: a list of interface numbers covering Classic Era (1.1x-1.5x),
  -- Forever (1.6x), TBC Anniversary (2.x), Mists (5.x) and retail (12.x). Same ranges as
  -- flavorFor in build.js.
  local has = {}
  for v in meta["Interface"]:gmatch("[^,]+") do
    local n = tonumber(v:match("^%s*(%d+)%s*$"))
    truthy(n, "Interface entry is not a number: " .. v)
    if n >= 16000 and n < 17000 then has.forever = true
    elseif n >= 10000 and n < 20000 then has.era = true
    elseif n >= 20000 and n < 30000 then has.tbc = true
    elseif n >= 50000 and n < 60000 then has.mists = true
    elseif n >= 120000 and n < 130000 then has.retail = true
    end
  end
  truthy(has.era, "Interface is missing the Classic Era (1.15) version")
  truthy(has.forever, "Interface is missing the Forever (1.60) version")
  truthy(has.tbc, "Interface is missing the TBC Anniversary (2.x) version")
  truthy(has.mists, "Interface is missing the Mists (5.x) version")
  truthy(has.retail, "Interface is missing the retail (12.x) version")
  eq(meta["SavedVariables"], "DrinkDB")
  eq(meta["Title"], "|cff33ccffDrink|r")
  -- The icon path must point at a file that ships in the addon folder.
  local icon = meta["IconTexture"]:match("^Interface\\AddOns\\Drink\\(.+)$")
  truthy(icon, "IconTexture should live under Interface\\AddOns\\Drink")
  truthy(exists("Drink/" .. icon:gsub("\\", "/") .. ".tga"), "IconTexture file missing")
end)

test("load: toc file order and existence", function()
  local files = tocFiles()
  eq(files, { "embeds.xml", "Locale.lua", "Logic.lua", "Drinks.lua", "Tally.lua", "Defaults.lua", "Compat.lua", "Controller.lua",
    "Alert.lua", "DrinkButton.lua", "Panels.lua", "Options.lua", "Feedback.lua", "Drink.lua" })
  for _, f in ipairs(files) do truthy(exists("Drink/" .. f), "missing Drink/" .. f) end
end)

test("load: toc opts into Snag's error reports", function()
  local _, meta = tocFiles()
  eq(meta["X-Snag"], "1")
  local deps = {}
  for name in (meta["OptionalDeps"] or ""):gmatch("[^,%s]+") do deps[name] = true end
  truthy(deps.Snag, "OptionalDeps names Snag: " .. tostring(meta["OptionalDeps"]))
end)

test("load: every addon lua file parses", function()
  local files = tocFiles()
  for _, f in ipairs(files) do
    if f:match("%.lua$") then
      local chunk, err = loadfile("Drink/" .. f)
      truthy(chunk, err)
    end
  end
end)

test("load: addon files avoid Lua 5.2+ only syntax", function()
  local files = tocFiles()
  for _, f in ipairs(files) do
    if f:match("%.lua$") then
      local src = read("Drink/" .. f):gsub("%-%-[^\n]*", ""):gsub('"[^"\n]*"', '""')
      truthy(not src:find("//", 1, true), f .. " uses //")
      truthy(not src:find("goto ", 1, true), f .. " uses goto")
      truthy(not src:find("::", 1, true), f .. " uses labels")
      truthy(not src:find("[^~<>=]~[^=]") , f .. " uses bitwise ~")
      truthy(not src:find("<<", 1, true) and not src:find(">>", 1, true), f .. " uses shifts")
    end
  end
end)

test("load: embeds.xml references existing files", function()
  local xml = read("Drink/embeds.xml")
  truthy(xml, "Drink/embeds.xml missing")
  local n = 0
  for path in xml:gmatch('file="([^"]+)"') do
    n = n + 1
    truthy(exists("Drink/" .. path:gsub("\\", "/")), "embeds.xml -> missing " .. path)
  end
  truthy(n >= 9, "expected at least 9 library includes, got " .. n)
end)

test("load: glue env implements the full controller env contract", function()
  local FakeEnv = require("fake_env")
  local addon
  local fakeDB = function(defaults)
    return { profile = deepcopy(defaults.profile), RegisterCallback = function() end }
  end
  local saved = { LibStub = _G.LibStub }
  _G.LibStub = function(name)
    if name == "AceAddon-3.0" then
      return { NewAddon = function(_, n) addon = { name = n }; return addon end }
    elseif name == "AceDB-3.0" then
      return { New = function(_, _, defaults) return fakeDB(defaults) end }
    end
    error("unexpected lib " .. tostring(name))
  end
  local ok, err = pcall(function()
    local ns = {}
    for _, f in ipairs({ "Logic", "Drinks", "Defaults", "Compat", "Controller", "Drink" }) do
      load_addon(ns, "Drink/" .. f .. ".lua")
    end
    addon:OnInitialize()
    local realEnv = ns.ctrl().env
    eq(_G["BINDING_NAME_CLICK DrinkUseButton:LeftButton"], "Use recommended drink")
    eq(_G.BINDING_HEADER_DRINK, "Drink")
    for k, v in pairs(FakeEnv.New()) do
      if type(v) == "function" and k ~= "advance" then
        truthy(type(realEnv[k]) == "function", "real env missing " .. k)
      end
    end
    for _, ev in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "UNIT_AURA", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA",
                            "GROUP_ROSTER_UPDATE" }) do
      truthy(type(addon[ev]) == "function", "missing handler " .. ev)
    end
  end)
  _G.LibStub = saved.LibStub
  if not ok then error(err, 0) end
end)

test("load: glue passes Edit Mode opening and closing on to the alert", function()
  local addon
  local saved = { LibStub = _G.LibStub, EditModeManagerFrame = _G.EditModeManagerFrame, EventRegistry = _G.EventRegistry }
  local callbacks = {}
  _G.EditModeManagerFrame = {}
  _G.EventRegistry = { RegisterCallback = function(_, event, fn) callbacks[event] = fn end }
  _G.LibStub = function(name)
    if name == "AceAddon-3.0" then
      return { NewAddon = function(_, n) addon = { name = n, RegisterEvent = function() end }; return addon end }
    elseif name == "AceDB-3.0" then
      return { New = function(_, _, defaults)
        return { profile = deepcopy(defaults.profile), RegisterCallback = function() end }
      end }
    end
    error("unexpected lib " .. tostring(name))
  end
  local ok, err = pcall(function()
    local ns = {}
    for _, f in ipairs({ "Logic", "Drinks", "Defaults", "Compat", "Controller", "Drink" }) do
      load_addon(ns, "Drink/" .. f .. ".lua")
    end
    addon:OnInitialize()
    local got = {}
    ns.Alert = { EditMode = function(open) got[#got + 1] = open end }
    addon:OnEnable()
    truthy(callbacks["EditMode.Enter"] and callbacks["EditMode.Exit"], "watching Edit Mode")
    callbacks["EditMode.Enter"](); callbacks["EditMode.Exit"]()
    eq(got, { true, false })
  end)
  for k in pairs({ LibStub = true, EditModeManagerFrame = true, EventRegistry = true }) do _G[k] = saved[k] end
  if not ok then error(err, 0) end
end)

test("load: glue gives the controller this character's saved runs and the dungeon's name", function()
  local addon, db
  local names = { "LibStub", "IsInInstance", "GetInstanceInfo", "time", "C_Timer", "InCombatLockdown", "UnitBuff",
    "C_UnitAuras", "GetTime" }
  local saved = {}
  for _, n in ipairs(names) do saved[n] = _G[n] end
  _G.IsInInstance = function() return true, "party" end
  _G.GetInstanceInfo = function() return "Deadmines", "party" end
  _G.time = function() return 12345 end
  _G.GetTime = function() return 50 end
  _G.C_Timer = { After = function() end }
  _G.InCombatLockdown = function() return false end
  _G.UnitBuff = function() return nil end
  _G.C_UnitAuras = nil
  _G.LibStub = function(name)
    if name == "AceAddon-3.0" then
      return { NewAddon = function(_, n) addon = { name = n }; return addon end }
    elseif name == "AceDB-3.0" then
      return { New = function(_, _, defaults)
        db = { profile = deepcopy(defaults.profile), char = deepcopy(defaults.char), RegisterCallback = function() end }
        return db
      end }
    end
    error("unexpected lib " .. tostring(name))
  end
  local ok, err = pcall(function()
    local ns = {}
    for _, f in ipairs({ "Logic", "Drinks", "Tally", "Defaults", "Compat", "Controller", "Drink" }) do
      load_addon(ns, "Drink/" .. f .. ".lua")
    end
    eq(ns.defaults.char, { runs = {} }, "saved per character")
    addon:OnInitialize()
    truthy(ns.ctrl().store == db.char, "the controller works on the saved table itself")
    addon:PLAYER_ENTERING_WORLD("PLAYER_ENTERING_WORLD", false, false)
    eq(db.char.run.name, "Deadmines")
    eq(db.char.run.seen, 12345, "stamped with the real-world clock")
  end)
  for _, n in ipairs(names) do _G[n] = saved[n] end
  if not ok then error(err, 0) end
end)

test("load: key binding file binds the drink button", function()
  local f = assert(io.open("Drink/Bindings.xml", "r"))
  local xml = f:read("*a"); f:close()
  truthy(xml:find('name="CLICK DrinkUseButton:LeftButton"', 1, true), "click binding")
  truthy(xml:find('header="DRINK"', 1, true), "header")
end)

-- /drink pause ends when I leave the group: on a roster update, and once a while after logging
-- in (group info isn't settled at login). Never right away and never on /reload.
test("load: glue resumes a pause when out of every group", function()
  local addon, db
  local names = { "LibStub", "IsInInstance", "GetInstanceInfo", "time", "C_Timer", "InCombatLockdown", "UnitBuff",
    "C_UnitAuras", "GetTime", "IsInGroup", "IsInRaid", "DEFAULT_CHAT_FRAME" }
  local saved = {}
  for _, n in ipairs(names) do saved[n] = _G[n] end
  local grouped, timers, lines = true, {}, {}
  _G.IsInGroup = function() return grouped end
  _G.IsInRaid = function() return false end
  _G.IsInInstance = function() return false, "none" end
  _G.GetInstanceInfo = function() return "Duskwood", "none" end
  _G.time = function() return 12345 end
  _G.GetTime = function() return 50 end
  _G.C_Timer = { After = function(delay, fn) timers[#timers + 1] = { delay = delay, fn = fn } end }
  _G.InCombatLockdown = function() return false end
  _G.UnitBuff = function() return nil end
  _G.C_UnitAuras = nil
  _G.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) lines[#lines + 1] = m end }
  _G.LibStub = function(name)
    if name == "AceAddon-3.0" then
      return { NewAddon = function(_, n) addon = { name = n }; return addon end }
    elseif name == "AceDB-3.0" then
      return { New = function(_, _, defaults)
        db = { profile = deepcopy(defaults.profile), char = deepcopy(defaults.char), RegisterCallback = function() end }
        return db
      end }
    end
    error("unexpected lib " .. tostring(name))
  end
  local function runTimers()
    local due = timers; timers = {}
    for _, t in ipairs(due) do t.fn() end
    return due
  end
  local ok, err = pcall(function()
    local ns = {}
    for _, f in ipairs({ "Logic", "Drinks", "Tally", "Defaults", "Compat", "Controller", "Drink" }) do
      load_addon(ns, "Drink/" .. f .. ".lua")
    end
    addon:OnInitialize()
    db.char.paused = true

    grouped = false -- logging in: group info isn't in yet
    addon:GROUP_ROSTER_UPDATE("GROUP_ROSTER_UPDATE")
    eq(db.char.paused, true, "a roster update before the world loads doesn't count")
    addon:PLAYER_ENTERING_WORLD("PLAYER_ENTERING_WORLD", true, false)
    addon:GROUP_ROSTER_UPDATE("GROUP_ROSTER_UPDATE")
    eq(db.char.paused, true, "nor one in the first seconds after logging in")
    grouped = true
    runTimers()
    eq(db.char.paused, true, "still grouped after the login check: still paused")
    eq(#lines, 0)

    addon:GROUP_ROSTER_UPDATE("GROUP_ROSTER_UPDATE")
    eq(db.char.paused, true, "still grouped: still paused")

    grouped = false
    addon:PLAYER_ENTERING_WORLD("PLAYER_ENTERING_WORLD", false, true) -- /reload
    runTimers()
    eq(db.char.paused, true, "a /reload never clears it")

    addon:PLAYER_ENTERING_WORLD("PLAYER_ENTERING_WORLD", true, false) -- logging in
    eq(db.char.paused, true, "not right away at login")
    local login
    for _, t in ipairs(timers) do if t.delay == 5 then login = t end end
    truthy(login, "a check 5s after login")
    runTimers()
    eq(db.char.paused, nil, "logged back in solo: resumed")
    eq(lines, { "|cff33ccffDrink|r: group messages back on (left the group)." })

    grouped = true; db.char.paused = true
    addon:GROUP_ROSTER_UPDATE("GROUP_ROSTER_UPDATE")
    grouped = false
    addon:GROUP_ROSTER_UPDATE("GROUP_ROSTER_UPDATE")
    eq(db.char.paused, nil, "left the group: resumed")
  end)
  for _, n in ipairs(names) do _G[n] = saved[n] end
  if not ok then error(err, 0) end
end)

-- Snag is an optional dependency: Drink must work the same with it missing.
local function enableWith(files)
  local addon, events = nil, {}
  local saved = { LibStub = _G.LibStub }
  _G.LibStub = function(name)
    if name == "AceAddon-3.0" then
      return { NewAddon = function(_, n)
        addon = { name = n, RegisterEvent = function(_, e) events[#events + 1] = e end }
        return addon
      end }
    elseif name == "AceDB-3.0" then
      return { New = function(_, _, defaults)
        return { profile = deepcopy(defaults.profile), RegisterCallback = function() end }
      end }
    end
    error("unexpected lib " .. tostring(name))
  end
  local ok, err = pcall(function()
    local ns = {}
    for _, f in ipairs(files) do load_addon(ns, "Drink/" .. f .. ".lua") end
    addon:OnInitialize()
    addon:OnEnable()
  end)
  _G.LibStub = saved.LibStub
  if not ok then error(err, 0) end
  return events
end

test("load: OnEnable works with no Snag loaded", function()
  local events = enableWith({ "Logic", "Drinks", "Tally", "Defaults", "Compat", "Controller", "Drink" })
  for _, ev in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "UNIT_AURA", "PLAYER_ENTERING_WORLD",
                        "ZONE_CHANGED_NEW_AREA", "GROUP_ROSTER_UPDATE" }) do
    local found = false
    for _, e in ipairs(events) do if e == ev then found = true end end
    truthy(found, "registered " .. ev)
  end
end)

-- Not in English: one note per account asking for feedback, a while after logging in.
test("load: glue shows the language feedback note once, after login, out of combat", function()
  local addon, db
  local names = { "LibStub", "IsInInstance", "GetInstanceInfo", "time", "C_Timer", "InCombatLockdown", "UnitBuff",
    "C_UnitAuras", "GetTime", "GetLocale", "print" }
  local saved = {}
  for _, n in ipairs(names) do saved[n] = _G[n] end
  local timers, printed, fighting = {}, {}, false
  _G.IsInInstance = function() return false, "none" end
  _G.GetInstanceInfo = function() return "Elwynn", "none" end
  _G.time = function() return 1 end
  _G.GetTime = function() return 1 end
  _G.C_Timer = { After = function(delay, fn) timers[#timers + 1] = { delay = delay, fn = fn } end }
  _G.InCombatLockdown = function() return fighting end
  _G.UnitBuff = function() return nil end
  _G.C_UnitAuras = nil
  _G.GetLocale = function() return "deDE" end
  _G.LibStub = function(name)
    if name == "AceAddon-3.0" then
      return { NewAddon = function(_, n) addon = { name = n }; return addon end }
    elseif name == "AceDB-3.0" then
      return { New = function(_, _, defaults)
        db = { profile = deepcopy(defaults.profile), char = deepcopy(defaults.char), global = {},
               RegisterCallback = function() end }
        return db
      end }
    end
    error("unexpected lib " .. tostring(name))
  end
  local function login()
    addon:PLAYER_ENTERING_WORLD("PLAYER_ENTERING_WORLD", true, false)
    local due = timers; timers = {}
    _G.print = function(m) printed[#printed + 1] = m end
    for _, t in ipairs(due) do t.fn() end
    _G.print = saved.print
  end
  local ok, err = pcall(function()
    local ns = {}
    for _, f in ipairs({ "Logic", "Drinks", "Tally", "Defaults", "Compat", "Controller", "Feedback", "Drink" }) do
      load_addon(ns, "Drink/" .. f .. ".lua")
    end
    addon:OnInitialize()
    fighting = true
    login()
    eq(#printed, 0, "not in combat")
    fighting = false
    login()
    eq(#printed, 1)
    truthy(printed[1]:find("Getränk", 1, true), "in the game's language")
    truthy(printed[1]:find("github.com/Chris221/Drink/issues", 1, true))
    login()
    eq(#printed, 1, "only once")
  end)
  for _, n in ipairs(names) do _G[n] = saved[n] end
  if not ok then error(err, 0) end
end)

test("feedback: no note on English clients; other languages without a translation get English", function()
  local ns = {}
  load_addon(ns, "Drink/Feedback.lua")
  local F = ns.Feedback
  eq(F.Message("enUS"), nil)
  eq(F.Message("enGB"), nil)
  for _, loc in ipairs({ "deDE", "frFR", "esES", "esMX", "ptBR", "itIT", "ruRU", "koKR", "zhCN", "zhTW", "xxXX" }) do
    truthy(F.Message(loc) and F.Message(loc):find("github.com/Chris221/Drink/issues", 1, true), loc)
  end
  truthy(F.Message("xxXX"):find("written in English", 1, true))
  local said = {}
  local store = {}
  eq(F.ShowOnce(store, "enUS", function(m) said[#said + 1] = m end), false)
  eq(store.localeFeedbackShown, nil, "English clients are never marked, so switching language still shows it")
  eq(F.ShowOnce(nil, "deDE", function(m) said[#said + 1] = m end), false)
  eq(#said, 0)
end)
