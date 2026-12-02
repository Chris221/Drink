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
    combat = false, secret = false, stack = "" }
  for k, v in pairs(o or {}) do env[k] = v end
  function env.geterrorhandler()
    return function(msg, ...) env.prevCalls[#env.prevCalls + 1] = { msg, ... }; return "prev" end
  end
  function env.seterrorhandler(fn) env.setCalls = env.setCalls + 1; env.handler = fn end
  function env.debugstack() return env.stack end
  function env.inCombat() return env.combat end
  function env.registerEvent(event, fn) env.handlers[event] = fn end
  function env.fire(event, ...) local h = env.handlers[event]; if h then h(event, ...) end end
  function env.bugGrabber() return env.bg end
  function env.eventRegistry() return env.er end
  function env.issecret() return env.secret end
  function env.playerName() return "Rénhild" end
  function env.realmNames() return { "Azjol-Nerub", "AzjolNerub" } end
  function env.version() return "1.2.0" end
  function env.interface() return 120107 end
  function env.build() return "12.0.7.65000" end
  function env.projectId() return 1 end
  function env.locale() return "enUS" end
  function env.time() return 1764650000 end
  function env.showPrompt(text, onCopy, onNotNow, onNever)
    if env.promptThrows then error("frame API missing") end
    env.prompts[#env.prompts + 1] = { text = text, onCopy = onCopy, onNotNow = onNotNow, onNever = onNever }
  end
  function env.showCopy(text, hint) env.copies[#env.copies + 1] = { text = text, hint = hint } end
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
  local r = ns.BugReport.Start({ folder = "Drink", title = "Drink", slash = "drink",
    state = function() return st end, env = env })
  return r, env, st
end

local function sayer()
  local said = {}
  return said, function(msg) said[#said + 1] = msg end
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
  local _, env, st = start({ env = { bg = bg } })
  bg:grab(OWN, "s")
  env.tick()
  eq(field(st.recent[1], "count"), "1")
  for _ = 1, 4 do bg:grab(OWN) end
  env.tick()
  eq(field(st.recent[1], "count"), "5")
  eq(#st.recent, 1)
  eq(#env.prompts, 1)
end)

test("bugreport: carried-over counter counts as one sighting", function()
  local bg = fakeBugGrabber({ callbacks = true })
  bg:grab(OWN, "s", nil, 7) -- counter 7 kept from earlier sessions, seen again this session
  local _, env, st = start({ env = { bg = bg } })
  eq(field(st.recent[1], "count"), "1")
  bg:grab(OWN)
  bg:grab(OWN)
  env.tick()
  eq(field(st.recent[1], "count"), "3")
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
  local _, env, st = start({ env = { bg = bg } })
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
  eq(field(st.recent[1], "count"), "2")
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
  local _, env, st = start({ env = { bg = bg, er = er } })
  for _ = 1, 50 do
    local e = bg:grab(OWN, "s")
    er:TriggerEvent("BugGrabber.BugGrabbed", tostring(e))
  end
  eq(#env.prompts, 1)
  eq(#st.recent, 1)
  eq(field(st.recent[1], "count"), "50")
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
  for i = 1, 7 do r:Capture("Interface/AddOns/Drink/X.lua:1: boom" .. i, "") end
  eq(#st.recent, 5)
  eq(field(st.recent[1], "message"), "Interface/AddOns/Drink/X.lua:1: boom7")
  eq(field(st.recent[5], "message"), "Interface/AddOns/Drink/X.lua:1: boom3")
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
  eq(said, { "Drink bug reports: dev mode on.", "Drink bug reports: dev mode off." })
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

test("bugreport: blocked action via buggrabber has no stack", function()
  local bg = fakeBugGrabber({ byId = true })
  local er = fakeEventRegistry()
  local _, env, st = start({ env = { bg = bg, er = er } })
  eq(env.handlers.ADDON_ACTION_BLOCKED, nil)
  local e = bg:grab("[ADDON_ACTION_BLOCKED] AddOn 'Drink' tried to call the protected function 'X'.",
    "[Interface/AddOns/!BugGrabber/BugGrabber.lua]:550: in function <x>")
  er:TriggerEvent("BugGrabber.BugGrabbed", tostring(e))
  eq(#st.recent, 1)
  eq(stackOf(st.recent[1]), "")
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
end)
