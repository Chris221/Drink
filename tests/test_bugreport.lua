-- BugReport glue: capture paths, dedupe, combat queue, prompt and slash, against a fake env.
local bit = dofile("tests/bit_shim.lua")

local HINT = "Press Ctrl+C, then paste it at chrissiena.com/bugs"
local OWN = "Interface/AddOns/Drink/Logic.lua:88: attempt to index a nil value"
local FOREIGN = "Interface/AddOns/Other/Thing.lua:12: boom"

-- Test-only base64 decode of a report's payload.
local function payloadOf(s)
  local b64 = s:match("^!CSBug:1:([^:]*):")
  local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
  local out, bits, nbits = {}, 0, 0
  for ch in b64:gmatch("[^=]") do
    bits = bits * 64 + (alphabet:find(ch, 1, true) - 1)
    nbits = nbits + 6
    if nbits >= 8 then
      nbits = nbits - 8
      out[#out + 1] = string.char(bits // (1 << nbits))
      bits = bits % (1 << nbits)
    end
  end
  return table.concat(out)
end

local function field(report, key)
  return payloadOf(report):match("\n?" .. key .. "=([^\n]*)")
end

local function stackOf(report)
  return payloadOf(report):match("\n\n(.*)$")
end

-- The server's ReportParser rules (addon-bugs/src/Report/ReportParser.php), as far as Lua
-- patterns can say them. Returns true, or false and the first rule broken.
local KEYS = { "addon", "version", "interface", "build", "flavor", "locale", "count", "time", "dev", "message" }
local function accepted(report, folder)
  local p = payloadOf(report)
  local sep = p:find("\n\n", 1, true)
  if not sep then return false, "no blank line" end
  local f, i = {}, 0
  for line in (p:sub(1, sep - 1) .. "\n"):gmatch("([^\n]*)\n") do
    i = i + 1
    local k, v = line:match("^([^=]*)=(.*)$")
    if k ~= KEYS[i] then return false, "key " .. i end
    f[k] = v
  end
  if i ~= #KEYS then return false, "key count" end
  local message, stack = f.message, p:sub(sep + 2)
  local chars = select(2, message:gsub("[^\128-\191]", ""))
  if f.addon ~= folder then return false, "addon" end
  if not (f.version:match("^v?%d+[%.%d]*$") and #f.version <= 32) then return false, "version " .. f.version end
  if not f.interface:match("^%d%d%d%d%d?%d?$") then return false, "interface" end
  if not f.count:match("^%d%d?%d?%d?%d?%d?$") then return false, "count " .. f.count end
  if not f.time:match("^%d+$") then return false, "time" end
  if f.dev ~= "0" and f.dev ~= "1" then return false, "dev" end
  if chars < 1 or chars > 1000 then return false, "message length" end
  local owned = false
  for _, needle in ipairs({ "AddOns/" .. folder .. "/", "AddOns\\" .. folder .. "\\" }) do
    if message:find(needle, 1, true) or stack:find(needle, 1, true) then owned = true end
  end
  if message:find("AddOn '" .. folder .. "'", 1, true) then owned = true end
  if not owned then return false, "ownership: " .. message end
  return true
end

local function acceptedOK(report, folder)
  local ok, why = accepted(report, folder or "Drink")
  truthy(ok, "server would reject: " .. tostring(why))
end

-- Blizzard's EventRegistry: callbacks registered with a table owner get (owner, ...).
local function fakeEventRegistry()
  local er = { cbs = {} }
  function er:RegisterCallback(event, fn, owner) self.cbs[#self.cbs + 1] = { event, fn, owner } end
  function er:TriggerEvent(event, ...)
    for _, c in ipairs(self.cbs) do if c[1] == event then c[2](c[3], ...) end end
  end
  return er
end

-- BugGrabber stand-in. o.byId: has GetErrorByID. o.callbacks: v11 with CallbackHandler
-- loadable. v11 runs setupCallbacks itself on ADDON_LOADED / PLAYER_LOGIN, so RegisterCallback
-- already exists when Start runs. The reporter must never register on it nor call setupCallbacks.
local function fakeBugGrabber(o)
  o = o or {}
  local bg = { db = {}, session = 7, setupCalls = 0, registers = 0 }
  function bg:GetDB() return self.db end
  function bg:GetSessionId() return self.session end
  if o.byId then
    function bg:GetErrorByID(id)
      for i = #self.db, 1, -1 do if tostring(self.db[i]) == id then return self.db[i] end end
    end
  end
  if o.callbacks then
    bg.cbs = {}
    function bg.setupCallbacks() bg.setupCalls = bg.setupCalls + 1 end
    function bg.RegisterCallback(owner, event, method)
      bg.registers = bg.registers + 1
      bg.cbs[#bg.cbs + 1] = { owner, event, method }
    end
  end
  -- CallbackHandler calls a function method as method(eventname, ...).
  function bg.fire(event, ...)
    for _, c in ipairs(bg.cbs or {}) do if c[2] == event then c[3](event, ...) end end
  end
  -- Like BugGrabber: a repeat bumps the counter on the existing entry.
  -- counter: start value for a new entry (BugGrabber carries counters across sessions).
  function bg:grab(message, stack, session, counter)
    for _, e in ipairs(self.db) do
      if e.message == message then e.counter = e.counter + 1; return e end
    end
    local e = { message = message, stack = stack or "", locals = "LOCALS-SECRET", session = session or self.session,
      time = 0, counter = counter or 1 }
    self.db[#self.db + 1] = e
    return e
  end
  return bg
end

local function fakeEnv(o)
  local env = { prompts = {}, copies = {}, printed = {}, handlers = {}, tickers = {}, prevCalls = {}, setCalls = 0,
    combat = false, secret = false, stack = "", clock = 1764650000, promptHides = 0, copyHides = 0,
    player = "Rénhild" }
  for k, v in pairs(o or {}) do env[k] = v end
  function env.geterrorhandler()
    return function(msg, ...) env.prevCalls[#env.prevCalls + 1] = { msg, ... }; return "prev" end
  end
  function env.seterrorhandler(fn) env.setCalls = env.setCalls + 1; env.handler = fn end
  function env.debugstack(level) env.stackLevel = level; return env.stack end
  function env.inCombat() return env.combat end
  function env.registerEvent(event, fn) env.handlers[event] = fn end
  function env.fire(event, ...) local h = env.handlers[event]; if h then h(event, ...) end end
  function env.bugGrabber() return env.bg end
  function env.eventRegistry() return env.er end
  function env.issecret() return env.secret end
  function env.playerName() return env.player end
  function env.realmNames() return { "Azjol-Nerub", "AzjolNerub" } end
  function env.version() return "1.2.0" end
  function env.interface() return 120107 end
  function env.build() return "12.0.7.65000" end
  function env.projectId() return 1 end
  function env.locale() return "enUS" end
  function env.time() return env.clock end
  function env.showPrompt(text, onCopy, onNotNow, onNever)
    if env.promptThrows then error("frame API missing") end
    env.prompts[#env.prompts + 1] = { text = text, onCopy = onCopy, onNotNow = onNotNow, onNever = onNever }
  end
  function env.showCopy(text, hint) env.copies[#env.copies + 1] = { text = text, hint = hint } end
  function env.hidePrompt() env.promptHides = env.promptHides + 1 end
  function env.hideCopy() env.copyHides = env.copyHides + 1 end
  function env.print(msg) env.printed[#env.printed + 1] = msg end
  function env.ticker(seconds, fn) env.tickers[#env.tickers + 1] = { seconds = seconds, fn = fn } end
  function env.tick() for _, t in ipairs(env.tickers) do t.fn() end end
  env.bit = bit
  return env
end

local function start(o)
  o = o or {}
  local ns = {}
  load_addon(ns, "Drink/BugReportCore.lua")
  load_addon(ns, "Drink/BugReport.lua")
  local env = fakeEnv(o.env)
  local st = o.state or { never = false, dev = false, recent = {} }
  local folder = o.folder or "Drink"
  local r = ns.BugReport.Start({ folder = folder, title = o.title or folder, slash = "drink",
    state = function() return st end, env = env })
  return r, env, st, ns
end

local function sayer()
  local said = {}
  return said, function(msg) said[#said + 1] = msg end
end

-- What the player gets from /<addon> bug: the newest report, brought up to date first.
local function shown(r, env)
  r:HandleSlash("show", function() end)
  return env.copies[#env.copies].text
end

test("bugreport: no buggrabber chains handler", function()
  local _, env, st = start()
  eq(env.setCalls, 1)
  local ret = env.handler(OWN, "extra")
  eq(ret, "prev")
  eq(env.prevCalls, { { OWN, "extra" } })
  eq(#st.recent, 1)
  eq(field(st.recent[1], "message"), OWN)
  eq(#env.prompts, 1)
  eq(env.prompts[1].text, "Drink hit an error. Help fix it?")
end)

test("bugreport: foreign error ignored", function()
  local _, env, st = start()
  env.handler(FOREIGN)
  eq(#st.recent, 0)
  eq(#env.prompts, 0)
  eq(env.prevCalls, { { FOREIGN } })
end)

test("bugreport: own frame in stack counts", function()
  local _, env, st = start({ env = { stack = "[string \"@Interface/AddOns/Drink/Logic.lua\"]:9: in function 'f'" } })
  env.handler("bad argument #1 to 'pairs'")
  eq(#st.recent, 1)
end)

test("bugreport: handler's own frame does not claim foreign errors", function()
  local _, env, st = start({ env = { stack = "[Interface/AddOns/Drink/BugReport.lua]:180: in function <x>\n"
    .. "[Interface/AddOns/ZeldaLoot_Classic/BugReport.lua]:180: in function <x>\n"
    .. "[Interface/AddOns/Other/Thing.lua]:12: in function 'f'" } })
  env.handler(FOREIGN)
  eq(#st.recent, 0)
  eq(env.prevCalls, { { FOREIGN } })
end)

-- With the game's call-stack heights the handler takes the stack the way BugGrabber does: from
-- the frame that raised the error, nothing above it. The same bug then gives the same stack (and
-- the same server fingerprint) with or without BugGrabber, and nothing is dropped from it.
test("bugreport: handler takes the stack from the error frame when heights are known", function()
  local crash = "[Interface/AddOns/Drink/BugReport.lua]:350: in function 'HandleSlash'\n"
    .. "[Interface/AddOns/Drink/Options.lua]:312: in function 'HandleSlash'"
  local _, env, st = start({ env = {
    stack = crash,
    callstackHeight = function() return 9 end,
    errorCallstackHeight = function() return 4 end,
  } })
  env.handler("Interface/AddOns/Drink/BugReport.lua:350: Drink test error")
  eq(env.stackLevel, 9 - (4 - 1))
  eq(stackOf(st.recent[1]), crash)
  eq(#env.prevCalls, 1)
end)

test("bugreport: without heights the handler falls back to debugstack(3) and drops its own frames", function()
  local _, env, st = start({ env = {
    stack = "[C]: in function 'pcall'\n[Interface/AddOns/Drink/BugReport.lua]:283: in function <x>\n"
      .. "[Interface/AddOns/Drink/Logic.lua]:88: in function 'ManaPercent'",
    errorCallstackHeight = function() return nil end,
  } })
  env.handler(OWN)
  eq(env.stackLevel, 3)
  eq(stackOf(st.recent[1]), "[C]: in function 'pcall'\n[Interface/AddOns/Drink/Logic.lua]:88: in function 'ManaPercent'")
end)

test("bugreport: a throwing height lookup still captures and calls prev", function()
  local _, env, st = start({ env = { stack = "", callstackHeight = function() error("nope") end,
    errorCallstackHeight = function() return 4 end } })
  eq(env.handler(OWN), "prev")
  eq(#st.recent, 1)
end)

test("bugreport: buggrabber v12 path", function()
  local bg = fakeBugGrabber({ byId = true })
  local er = fakeEventRegistry()
  local _, env, st = start({ env = { bg = bg, er = er } })
  local e = bg:grab(OWN, "stack line")
  er:TriggerEvent("BugGrabber.BugGrabbed", tostring(e))
  eq(#st.recent, 1)
  eq(#env.prompts, 1)
  eq(env.setCalls, 0)
  eq(stackOf(st.recent[1]), "stack line")
  eq(payloadOf(st.recent[1]):find("LOCALS-SECRET", 1, true), nil)
  -- The poller always runs alongside (Ruling A5).
  eq(#env.tickers, 1)
end)

test("bugreport: buggrabber v11 path (realistic) polls, never registers", function()
  -- v11.2.7 on modern Classic: EventRegistry and GetErrorByID exist but never fire, and
  -- RegisterCallback already exists (BugGrabber ran setupCallbacks itself). Registering would
  -- silence BugGrabber's chat notice for every addon, so the reporter only polls.
  local bg = fakeBugGrabber({ byId = true, callbacks = true })
  local er = fakeEventRegistry()
  local _, env, st = start({ env = { bg = bg, er = er } })
  eq(bg.setupCalls, 0)
  eq(bg.registers, 0)
  eq(#env.tickers, 1)
  eq(env.tickers[1].seconds, 5)
  local e = bg:grab(OWN, "s")
  bg.fire("BugGrabber_BugGrabbed", e)
  eq(#st.recent, 0)
  env.tick()
  eq(#st.recent, 1)
  eq(#env.prompts, 1)
  eq(env.setCalls, 0)
end)

test("bugreport: event then poll of the same occurrence gives one capture", function()
  local bg = fakeBugGrabber({ byId = true, callbacks = true })
  local er = fakeEventRegistry()
  local _, env, st = start({ env = { bg = bg, er = er } })
  local e = bg:grab(OWN, "s")
  er:TriggerEvent("BugGrabber.BugGrabbed", tostring(e))
  env.tick()
  eq(#env.prompts, 1)
  eq(#st.recent, 1)
  eq(field(st.recent[1], "count"), "1")
end)

test("bugreport: N repeats between ticks raise count by N", function()
  local bg = fakeBugGrabber({ callbacks = true })
  local r, env, st = start({ env = { bg = bg } })
  bg:grab(OWN, "s")
  env.tick()
  eq(field(st.recent[1], "count"), "1")
  for _ = 1, 4 do bg:grab(OWN) end
  env.tick()
  eq(field(shown(r, env), "count"), "5")
  eq(#st.recent, 1)
  eq(#env.prompts, 1)
end)

test("bugreport: carried-over counter counts as one sighting", function()
  local bg = fakeBugGrabber({ callbacks = true })
  bg:grab(OWN, "s", nil, 7) -- counter 7 kept from earlier sessions, seen again this session
  local r, env, st = start({ env = { bg = bg } })
  eq(field(st.recent[1], "count"), "1")
  bg:grab(OWN)
  bg:grab(OWN)
  env.tick()
  eq(field(shown(r, env), "count"), "3")
end)

test("bugreport: throwing debugstack still calls prev", function()
  local _, env, st = start()
  function env.debugstack() error("no stack today") end
  local ret = env.handler(OWN, "extra")
  eq(ret, "prev")
  eq(env.prevCalls, { { OWN, "extra" } })
  eq(#st.recent, 1)
end)

test("bugreport: polling fallback", function()
  local bg = fakeBugGrabber({ callbacks = true })
  local r, env, st = start({ env = { bg = bg } })
  eq(bg.setupCalls, 0)
  eq(#env.tickers, 1)
  eq(env.tickers[1].seconds, 5)
  bg:grab(FOREIGN)
  bg:grab(OWN, "s")
  eq(#st.recent, 0)
  env.tick()
  eq(#st.recent, 1)
  eq(field(st.recent[1], "message"), OWN)
  env.tick()
  eq(#st.recent, 1)
  eq(field(st.recent[1], "count"), "1")
  bg:grab(OWN)
  env.tick()
  eq(#env.prompts, 1)
  eq(field(shown(r, env), "count"), "2")
end)

test("bugreport: startup scan", function()
  local bg = fakeBugGrabber({ byId = true })
  bg:grab("Interface/AddOns/Drink/Old.lua:1: last session", "", 6)
  bg:grab(FOREIGN)
  bg:grab(OWN, "s")
  local _, env, st = start({ env = { bg = bg, er = fakeEventRegistry() } })
  eq(#st.recent, 1)
  eq(field(st.recent[1], "message"), OWN)
  eq(#env.prompts, 1)
end)

test("bugreport: real stack format", function()
  local bg = fakeBugGrabber({ byId = true })
  local er = fakeEventRegistry()
  local _, _, st = start({ env = { bg = bg, er = er } })
  local e = bg:grab("attempt to compare number with nil", "[Interface/AddOns/Drink/Logic.lua]:88: in function 'X'")
  er:TriggerEvent("BugGrabber.BugGrabbed", tostring(e))
  eq(#st.recent, 1)
end)

test("bugreport: GetErrorByID throws", function()
  local bg = fakeBugGrabber()
  function bg:GetErrorByID() error("db gone") end
  local er = fakeEventRegistry()
  local _, env, st = start({ env = { bg = bg, er = er } })
  bg:grab(OWN)
  er:TriggerEvent("BugGrabber.BugGrabbed", "table: 0x1")
  eq(#st.recent, 0)
  eq(#env.printed, 0)
end)

test("bugreport: repeat 50 times gives one prompt", function()
  local bg = fakeBugGrabber({ byId = true })
  local er = fakeEventRegistry()
  local r, env, st = start({ env = { bg = bg, er = er } })
  for _ = 1, 50 do
    local e = bg:grab(OWN, "s")
    er:TriggerEvent("BugGrabber.BugGrabbed", tostring(e))
  end
  eq(#env.prompts, 1)
  eq(#st.recent, 1)
  eq(field(shown(r, env), "count"), "50")
end)

test("bugreport: combat queues prompt", function()
  local r, env = start({ env = { combat = true } })
  r:Capture(OWN, "")
  eq(#env.prompts, 0)
  env.combat = false
  env.fire("PLAYER_REGEN_ENABLED")
  eq(#env.prompts, 1)
  env.fire("PLAYER_REGEN_ENABLED")
  eq(#env.prompts, 1)
end)

test("bugreport: prompt buttons", function()
  local r, env, st = start()
  r:Capture(OWN, "")
  local p = env.prompts[1]
  p.onCopy()
  eq(env.copies, { { text = st.recent[1], hint = HINT } })
  p.onNotNow()
  eq(st.never, false)
  p.onNever()
  eq(st.never, true)
  r:Capture("Interface/AddOns/Drink/B.lua:1: second", "")
  eq(#env.prompts, 1)
  eq(#st.recent, 2)
end)

test("bugreport: never suppresses prompt but keeps recent", function()
  local r, env, st = start({ state = { never = true, dev = false, recent = {} } })
  r:Capture(OWN, "")
  eq(#env.prompts, 0)
  eq(#st.recent, 1)
  local said, say = sayer()
  r:HandleSlash("", say)
  eq(env.copies, { { text = st.recent[1], hint = HINT } })
  eq(said, {})
  r:HandleSlash("reset", say)
  eq(st.never, false)
end)

test("bugreport: show with nothing captured", function()
  local r, env = start()
  local said, say = sayer()
  r:HandleSlash("show", say)
  eq(said, { "No errors captured." })
  eq(#env.copies, 0)
end)

test("bugreport: recent capped at 5, newest first", function()
  local r, _, st = start()
  -- Letter suffixes: digits are stripped from the dedupe key (Ruling A8).
  for _, s in ipairs({ "a", "b", "c", "d", "e", "f", "g" }) do r:Capture("Interface/AddOns/Drink/X.lua:1: boom" .. s, "") end
  eq(#st.recent, 5)
  eq(field(st.recent[1], "message"), "Interface/AddOns/Drink/X.lua:1: boomg")
  eq(field(st.recent[5], "message"), "Interface/AddOns/Drink/X.lua:1: boomc")
end)

-- Saved reports outlive the session, and every session writes a new string for the same error:
-- a new report replaces the older ones of the same error, so the copy box has one line per error.
test("bugreport: a new report replaces saved ones of the same error from earlier sessions", function()
  local r1, _, st = start()
  r1:Capture(OWN, "")
  r1:Capture("Interface/AddOns/Drink/B.lua:2: other", "")
  local older = st.recent[2]
  eq(#st.recent, 2)
  st.dev = true -- the next session's string differs (dev flag), as it would by count or time
  local r2 = start({ state = st })
  r2:Capture(OWN, "")
  eq(#st.recent, 2)
  eq(field(st.recent[1], "dev"), "1")
  eq(field(st.recent[1], "message"), OWN)
  eq(field(st.recent[2], "message"), "Interface/AddOns/Drink/B.lua:2: other")
  truthy(st.recent[1] ~= older, "replaced with the new string")
  -- The same error again: still one line.
  r2:Capture("Interface/AddOns/Drink/B.lua:2: other", "")
  eq(#st.recent, 2)
  -- Moved to another line (an update shifted the code): the same error, as the site sees it.
  r2:Capture("Interface/AddOns/Drink/B.lua:3: other", "")
  eq(#st.recent, 2)
  eq(field(st.recent[1], "message"), "Interface/AddOns/Drink/B.lua:3: other")
  -- The same message from another function is a different error.
  r2:Capture("Interface/AddOns/Drink/B.lua:9: other", "[Interface/AddOns/Drink/B.lua]:9: in function 'Other'")
  eq(#st.recent, 3)
  -- Strings that aren't reports are left alone, not matched.
  table.insert(st.recent, "junk")
  r2:Capture("Interface/AddOns/Drink/C.lua:4: new", "")
  eq(st.recent[#st.recent], "junk")
end)

-- The site takes up to 5 reports in one paste, one per line: /<addon> bug hands over all of them.
test("bugreport: show copies every saved report, one per line", function()
  local r, env, st = start()
  r:Capture("Interface/AddOns/Drink/A.lua:1: first", "")
  r:Capture("Interface/AddOns/Drink/B.lua:2: second", "")
  r:Capture("Interface/AddOns/Drink/C.lua:3: third", "")
  r:HandleSlash("show", function() end)
  eq(env.copies[#env.copies], {
    text = st.recent[1] .. "\n" .. st.recent[2] .. "\n" .. st.recent[3],
    hint = "Press Ctrl+C, then paste them all at chrissiena.com/bugs",
  })
  -- A prompt still offers only its own report.
  env.prompts[1].onCopy()
  eq(env.copies[#env.copies].hint, HINT)
  truthy(not env.copies[#env.copies].text:find("\n", 1, true), "one report only")
end)

test("bugreport: dev flag in report", function()
  local r, _, st = start()
  local said, say = sayer()
  r:HandleSlash("dev", say)
  eq(st.dev, true)
  r:Capture(OWN, "")
  eq(field(st.recent[1], "dev"), "1")
  r:HandleSlash("dev", say)
  eq(st.dev, false)
  -- The host's say adds the addon's name (M2).
  eq(said, { "bug reports: dev mode on.", "bug reports: dev mode off." })
end)

test("bugreport: crash needs dev", function()
  local r, _, st = start()
  local said, say = sayer()
  local ok = pcall(r.HandleSlash, r, "crash", say)
  eq(ok, true)
  eq(said, { "Turn on /drink bug dev first." })
  st.dev = true
  local ok2, err = pcall(r.HandleSlash, r, "crash", say)
  eq(ok2, false)
  truthy(tostring(err):find("Drink test error", 1, true), tostring(err))
  truthy(tostring(err):find("BugReport.lua", 1, true), "raised from BugReport.lua: " .. tostring(err))
end)

test("bugreport: blocked action without buggrabber", function()
  local _, env, st = start()
  env.fire("ADDON_ACTION_BLOCKED", "Other", "CastSpellByName")
  eq(#st.recent, 0)
  env.fire("ADDON_ACTION_BLOCKED", "Drink", "CastSpellByName")
  eq(#st.recent, 1)
  eq(field(st.recent[1], "message"),
    "[ADDON_ACTION_BLOCKED] AddOn 'Drink' tried to call the protected function 'CastSpellByName'.")
  eq(stackOf(st.recent[1]), "")
  env.fire("ADDON_ACTION_FORBIDDEN", "Drink", "UseAction")
  eq(field(st.recent[1], "message"),
    "[ADDON_ACTION_FORBIDDEN] AddOn 'Drink' tried to call the protected function 'UseAction'.")
end)

-- I4 (Ruling A9): BugGrabber translates its blocked-action text in 7 locales, so the reporter
-- listens to the events itself, BugGrabber or not, and skips BugGrabber's copies.
test("bugreport: blocked action with buggrabber comes from the event, in English", function()
  local bg = fakeBugGrabber({ byId = true })
  local er = fakeEventRegistry()
  local _, env, st = start({ env = { bg = bg, er = er } })
  truthy(env.handlers.ADDON_ACTION_BLOCKED, "ADDON_ACTION_BLOCKED registered")
  truthy(env.handlers.ADDON_ACTION_FORBIDDEN, "ADDON_ACTION_FORBIDDEN registered")
  for _, m in ipairs({
    "[ADDON_ACTION_BLOCKED] AddOn 'Drink' tried to call the protected function 'X'.",
    "[ADDON_ACTION_BLOCKED] El addon 'Drink' ha intentado llamar a la función protegida 'X'.",
    "[ADDON_ACTION_FORBIDDEN] O Addon 'Drink' tentou chamar a função protegida 'X'.",
  }) do
    local e = bg:grab(m, "[Interface/AddOns/!BugGrabber/BugGrabber.lua]:550: in function <x>\n"
      .. "[Interface/AddOns/Drink/Logic.lua]:3: in function <x>")
    er:TriggerEvent("BugGrabber.BugGrabbed", tostring(e))
  end
  env.tick()
  eq(#st.recent, 0)
  eq(#env.prompts, 0)
  env.fire("ADDON_ACTION_BLOCKED", "Drink", "X")
  eq(#st.recent, 1)
  eq(field(st.recent[1], "message"), "[ADDON_ACTION_BLOCKED] AddOn 'Drink' tried to call the protected function 'X'.")
  eq(stackOf(st.recent[1]), "")
  acceptedOK(st.recent[1])
  eq(#env.prompts, 1)
  env.fire("ADDON_ACTION_FORBIDDEN", "Other", "X")
  eq(#st.recent, 1)
end)

test("bugreport: secret message skipped", function()
  local r, env, st = start({ env = { secret = true } })
  local ok = pcall(r.Capture, r, OWN, "")
  eq(ok, true)
  env.handler(OWN)
  eq(#st.recent, 0)
  eq(#env.prompts, 0)
  eq(#env.printed, 0)
end)

test("bugreport: reporter internal error contained", function()
  local r, env, st = start({ env = { promptThrows = true } })
  local ok = pcall(r.Capture, r, OWN, "")
  eq(ok, true)
  eq(#env.printed, 1)
  truthy(env.printed[1]:find("bug reporter", 1, true), env.printed[1])
  eq(#st.recent, 1)
  ok = pcall(r.Capture, r, "Interface/AddOns/Drink/B.lua:1: second", "")
  eq(ok, true)
  eq(#env.printed, 1)
end)

test("bugreport: scrubbed", function()
  local r, _, st = start()
  r:Capture("Interface/AddOns/Drink/Chat.lua:5: no target Rénhild-Azjol-Nerub", "in Rénhild AzjolNerub")
  local msg = field(st.recent[1], "message")
  eq(msg, "Interface/AddOns/Drink/Chat.lua:5: no target <player>-<realm>")
  eq(stackOf(st.recent[1]), "in <player> <realm>")
end)

test("bugreport: report fields", function()
  local r, _, st = start()
  r:Capture(OWN, "")
  local p = payloadOf(st.recent[1])
  truthy(p:find("addon=Drink\nversion=1.2.0\ninterface=120107\nbuild=12.0.7.65000\nflavor=retail\n"
    .. "locale=enUS\ncount=1\ntime=1764650000\ndev=0\n", 1, true), p)
  acceptedOK(st.recent[1])
end)

-- Final-review fix wave -------------------------------------------------------------------

-- C1: Drink's embedded CallbackHandler/AceEvent copies often run other addons' callbacks.
test("bugreport: foreign error passing through Drink's embedded lib is not ours", function()
  local _, env, st = start({ env = { stack =
    "[string \"@Interface/AddOns/ElvUI/Core/Modules/Misc.lua\"]:44: in function <x>\n"
    .. "[C]: in function `securecallfunction`\n"
    .. "[string \"@Interface/AddOns/Drink/Libs/CallbackHandler-1.0/CallbackHandler-1.0.lua\"]:19: in function <x>" } })
  env.handler("Interface/AddOns/ElvUI/Core/Modules/Misc.lua:44: attempt to index a nil value")
  eq(#st.recent, 0)
  eq(#env.prompts, 0)
  eq(#env.prevCalls, 1)
end)

test("bugreport: Drink's own error passing through a lib is still ours", function()
  local _, env, st = start({ env = { stack =
    "[string \"@Interface/AddOns/Drink/Libs/AceDB-3.0/AceDB-3.0.lua\"]:9: in function <x>\n"
    .. "[string \"@Interface/AddOns/Drink/Drink.lua\"]:110: in function 'OnInitialize'" } })
  env.handler("Interface/AddOns/Drink/Libs/AceDB-3.0/AceDB-3.0.lua:9: bad usage")
  eq(#st.recent, 1)
  acceptedOK(st.recent[1])
end)

-- C2: scrubbing a character name must not eat the ownership needle.
test("bugreport: a character named like the folder still gets an accepted report", function()
  for _, c in ipairs({ { "Drink", "Drink" }, { "ZeldaLoot_Classic", "Zelda" }, { "ZeldaLoot_Classic", "Loot" },
                       { "ZeldaLoot_Classic", "Classic" }, { "Drink", "Interface" } }) do
    local r, _, st = start({ folder = c[1], env = { player = c[2] } })
    r:Capture("Interface/AddOns/" .. c[1] .. "/X.lua:1: " .. c[2] .. " has no target",
      "[string \"@Interface/AddOns/" .. c[1] .. "/X.lua\"]:1: in function <Interface/AddOns/" .. c[1] .. "/X.lua:1>")
    eq(field(st.recent[1], "message"), "Interface/AddOns/" .. c[1] .. "/X.lua:1: <player> has no target", c[2])
    local ok, why = accepted(st.recent[1], c[1])
    truthy(ok, c[2] .. ": server would reject: " .. tostring(why))
  end
  local _, env, st = start({ env = { player = "Drink" } })
  env.fire("ADDON_ACTION_BLOCKED", "Drink", "CastSpellByName")
  eq(field(st.recent[1], "message"),
    "[ADDON_ACTION_BLOCKED] AddOn 'Drink' tried to call the protected function 'CastSpellByName'.")
  acceptedOK(st.recent[1])
end)

-- I1 (Ruling A10): count clamp, lazy encode.
test("bugreport: count is clamped for the server", function()
  local bg = fakeBugGrabber({ callbacks = true })
  local r, env = start({ env = { bg = bg } })
  local e = bg:grab(OWN, "s")
  env.tick()
  e.counter = e.counter + 5000000
  env.tick()
  local report = shown(r, env)
  eq(field(report, "count"), "999999")
  acceptedOK(report)
end)

test("bugreport: repeats re-encode at most once a second; what's shown is current", function()
  local r, env, st, ns = start()
  local encodes, real = 0, ns.BugReportCore.encode
  ns.BugReportCore.encode = function(...) encodes = encodes + 1; return real(...) end
  for _ = 1, 100 do env.handler(OWN) end
  eq(encodes, 1)
  eq(#st.recent, 1)
  eq(field(st.recent[1], "count"), "1") -- not yet re-encoded: same second
  env.clock = env.clock + 1
  env.handler(OWN)
  eq(encodes, 2)
  eq(field(st.recent[1], "count"), "101")
  env.handler(OWN)
  eq(encodes, 2)
  eq(field(shown(r, env), "count"), "102")
  eq(encodes, 3)
  eq(#st.recent, 1)
  shown(r, env) -- nothing new: no re-encode
  eq(encodes, 3)
end)

test("bugreport: prompt Copy shows the current count", function()
  local _, env = start({ env = { combat = true } })
  for _ = 1, 3 do env.handler(OWN) end
  env.combat = false
  env.fire("PLAYER_REGEN_ENABLED")
  env.prompts[1].onCopy()
  eq(field(env.copies[1].text, "count"), "3")
end)

test("bugreport: a repeat moves its report to the front; logout saves current counts", function()
  local r, env, st = start()
  local B = "Interface/AddOns/Drink/B.lua:1: other"
  r:Capture(OWN, "")
  r:Capture(B, "")
  r:Capture(OWN, "")
  eq(#st.recent, 2)
  eq(field(st.recent[1], "message"), OWN)
  eq(field(st.recent[2], "message"), B)
  r:Capture(B, "")
  r:Capture(B, "")
  env.fire("PLAYER_LOGOUT")
  eq(field(st.recent[1], "message"), B)
  eq(field(st.recent[1], "count"), "3")
  eq(field(st.recent[2], "count"), "2")
end)

-- I3 (Ruling A8): prompt policy.
test("bugreport: messages differing only in numbers or addresses are one error", function()
  local r, env, st = start()
  r:Capture("Interface/AddOns/Drink/Logic.lua:88: bad index 12 (table: 000001F2ABCD1234)", "")
  r:Capture("Interface/AddOns/Drink/Logic.lua:88: bad index 345 (table: 000001F2ABCD9876)", "")
  r:Capture("Interface/AddOns/Drink/Logic.lua:88: bad index 6 (table: 0x7ffab0011223)", "")
  eq(#env.prompts, 1)
  eq(#st.recent, 1)
  eq(field(shown(r, env), "count"), "3")
end)

test("bugreport: at most 3 prompts a session", function()
  local r, env, st = start()
  for _, s in ipairs({ "a", "b", "c", "d", "e" }) do r:Capture("Interface/AddOns/Drink/X.lua:1: boom" .. s, "") end
  eq(#env.prompts, 3)
  eq(#st.recent, 5)
end)

test("bugreport: after Not now, no more prompts this session; capture and /bug go on", function()
  local r, env, st = start()
  r:Capture(OWN, "")
  env.prompts[1].onNotNow()
  r:Capture("Interface/AddOns/Drink/B.lua:1: second", "")
  env.combat = true
  r:Capture("Interface/AddOns/Drink/C.lua:1: third", "")
  env.combat = false
  env.fire("PLAYER_REGEN_ENABLED")
  eq(#env.prompts, 1)
  eq(#st.recent, 3)
  eq(st.never, false)
  eq(field(shown(r, env), "message"), "Interface/AddOns/Drink/C.lua:1: third")
end)

test("bugreport: seen stops growing at 100 errors; known ones still count", function()
  local r, env, st = start()
  local function msg(i) -- letters only: digits collapse into one key
    return "Interface/AddOns/Drink/X.lua:1: boom " .. string.char(97 + i % 26) .. string.char(97 + (i // 26) % 26)
  end
  for i = 1, 120 do r:Capture(msg(i), "") end
  eq(field(st.recent[1], "message"), msg(100))
  r:Capture(msg(1), "")
  local report = shown(r, env)
  eq(field(report, "message"), msg(1))
  eq(field(report, "count"), "2")
end)

-- I5: frames never stay up into combat.
test("bugreport: combat hides the prompt and copy box; the prompt comes back after", function()
  local r, env = start()
  r:Capture(OWN, "")
  eq(#env.prompts, 1)
  env.combat = true
  env.fire("PLAYER_REGEN_DISABLED")
  eq(env.promptHides, 1)
  eq(env.copyHides, 1)
  env.combat = false
  env.fire("PLAYER_REGEN_ENABLED")
  eq(#env.prompts, 2)
  eq(env.prompts[2].text, "Drink hit an error. Help fix it?")
  env.prompts[2].onCopy()
  eq(field(env.copies[1].text, "message"), OWN)
  -- The prompt shown twice counts once against the session's 3.
  r:Capture("Interface/AddOns/Drink/B.lua:1: b", "")
  r:Capture("Interface/AddOns/Drink/C.lua:1: c", "")
  eq(#env.prompts, 4)
  r:Capture("Interface/AddOns/Drink/D.lua:1: d", "")
  eq(#env.prompts, 4)
  -- A dismissed prompt is not brought back by the next fight.
  env.prompts[4].onCopy()
  env.fire("PLAYER_REGEN_DISABLED")
  eq(env.promptHides, 1)
  eq(env.copyHides, 2)
  env.fire("PLAYER_REGEN_ENABLED")
  eq(#env.prompts, 4)
end)

-- M1: the server needs 1..1000 message characters.
test("bugreport: an empty message owned through the stack gives an accepted report", function()
  local _, env, st = start({ env = { stack = "[string \"@Interface/AddOns/Drink/Logic.lua\"]:9: in function f" } })
  env.handler("")
  eq(#st.recent, 1)
  eq(field(st.recent[1], "message"), "(no message)")
  acceptedOK(st.recent[1])
end)

-- M2: the host's say adds the addon's name; the reporter never does.
test("bugreport: slash replies leave the addon's name to the host", function()
  local r = start()
  local said, say = sayer()
  for _, a in ipairs({ "dev", "dev", "reset", "crash", "bogus", "show" }) do r:HandleSlash(a, say) end
  eq(#said, 6)
  for _, m in ipairs(said) do truthy(not m:find("Drink", 1, true), m) end
end)

-- The real env, against stubbed WoW globals: version fallback (M1) and combat hiding (I5).
test("bugreport: real env reports version 0 without metadata and hides its frames in combat", function()
  local frames = {}
  local function stub(kind, parent)
    local f = { kind = kind, parent = parent, shown = false, focus = false, scripts = {}, events = {} }
    function f:Show() self.shown = true end
    function f:Hide()
      self.shown = false
      if self.scripts.OnHide then self.scripts.OnHide(self) end
    end
    function f:IsShown() return self.shown end
    function f:SetScript(name, fn) self.scripts[name] = fn end
    function f:RegisterEvent(e) self.events[e] = true end
    function f:SetFocus() self.focus = true end
    function f:ClearFocus() self.focus = false end
    function f:SetText(t) self.textValue = t end
    function f:CreateFontString() return stub("FontString", self) end
    frames[#frames + 1] = f
    return setmetatable(f, { __index = function() return function() end end })
  end
  local G = {
    geterrorhandler = function() return function() end end,
    seterrorhandler = function(fn) frames.handler = fn end,
    debugstack = function() return "" end,
    bit = bit, print = function(m) frames.printed = m end,
    InCombatLockdown = function() return frames.combat end,
    BugGrabber = false, EventRegistry = false, issecretvalue = false,
    UnitName = function() return "Bob" end,
    GetRealmName = function() return "Stormrage" end, GetNormalizedRealmName = function() return "Stormrage" end,
    C_AddOns = { GetAddOnMetadata = function() return nil end }, GetAddOnMetadata = false,
    GetBuildInfo = function() return "1.15.8", "64000", "x", 11508 end,
    WOW_PROJECT_ID = 2, GetLocale = function() return "enUS" end, time = function() return 1764650000 end,
    C_Timer = { NewTicker = function() end },
    CreateFrame = function(kind, _, parent) return stub(kind, parent) end,
    UIParent = {}, BackdropTemplateMixin = false, ChatFontNormal = {},
  }
  local saved = {}
  for k, v in pairs(G) do saved[k] = _G[k]; if v == false then _G[k] = nil else _G[k] = v end end
  local ok, err = pcall(function()
    local ns = {}
    load_addon(ns, "Drink/BugReportCore.lua")
    load_addon(ns, "Drink/BugReport.lua")
    local st = { never = false, dev = false, recent = {} }
    local r = ns.BugReport.Start({ folder = "Drink", title = "Drink", slash = "drink", state = function() return st end })
    local eventFrame
    for _, f in ipairs(frames) do if f.events.PLAYER_REGEN_DISABLED then eventFrame = f end end
    truthy(eventFrame, "PLAYER_REGEN_DISABLED registered on the reporter's own frame")
    truthy(eventFrame.events.ADDON_ACTION_BLOCKED and eventFrame.events.ADDON_ACTION_FORBIDDEN, "blocked events")
    frames.handler(OWN)
    eq(frames.printed, nil)
    eq(field(st.recent[1], "version"), "0")
    acceptedOK(st.recent[1])
    local prompt
    for _, f in ipairs(frames) do if rawget(f, "onCopy") then prompt = f end end
    truthy(prompt and prompt.shown, "prompt shown")
    frames.combat = true
    eventFrame.scripts.OnEvent(eventFrame, "PLAYER_REGEN_DISABLED")
    eq(prompt.shown, false)
    frames.combat = false
    eventFrame.scripts.OnEvent(eventFrame, "PLAYER_REGEN_ENABLED")
    eq(prompt.shown, true)
    r:HandleSlash("show", function() end)
    local copy
    for _, f in ipairs(frames) do if rawget(f, "box") then copy = f end end
    truthy(copy and copy.shown and copy.box.focus, "copy box open and focused")
    eventFrame.scripts.OnEvent(eventFrame, "PLAYER_REGEN_DISABLED")
    eq(copy.shown, false)
    eq(copy.box.focus, false)
    eq(frames.printed, nil)
  end)
  for k in pairs(G) do _G[k] = saved[k] end
  if not ok then error(err, 0) end
end)
