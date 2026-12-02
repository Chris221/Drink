-- Canonical copy lives in Chris221/Drink. Copy verbatim into other addons; do not edit there.
-- Catches this addon's own Lua errors and offers the player a "!CSBug:1:" report to paste at
-- chrissiena.com/bugs. Every WoW call goes through `env`, so the logic runs under plain Lua in
-- tests; the real env (globals and frames) is only built when Start is called without one.
local ADDON, ns = ...
local Core = ns.BugReportCore
local BugReport = {}
ns.BugReport = BugReport

local HINT = "Press Ctrl+C, then paste it at chrissiena.com/bugs"
local MAX_RECENT = 5
local POLL_SECONDS = 5
local BLOCKED_PREFIX = "[ADDON_ACTION_"
local BLOCKED_FORMAT = "[%s] AddOn '%s' tried to call the protected function '%s'."

local Reporter = {}
Reporter.__index = Reporter

local buildRealEnv -- defined at the bottom

-- Print once, then stay quiet: a broken reporter must never spam chat or recurse.
function Reporter:fail(err)
  if self.failed then return end
  self.failed = true
  pcall(function() self.env.print(self.title .. " bug reporter: internal error: " .. tostring(err)) end)
end

-- Run self:fn(...) so that nothing it raises escapes.
function Reporter:guard(fn, ...)
  local ok, err = pcall(fn, self, ...)
  if not ok then self:fail(err) end
end

function Reporter:state()
  local st = self.opts.state() or self.spare
  if type(st.recent) ~= "table" then st.recent = {} end
  return st
end

function Reporter:scrub(s)
  local env, list = self.env, {}
  local name = env.playerName()
  if type(name) == "string" and not env.issecret(name) then
    list[#list + 1] = name
    list[#list + 1] = "<player>"
  end
  for _, realm in ipairs(env.realmNames() or {}) do
    if type(realm) == "string" and not env.issecret(realm) then
      list[#list + 1] = realm
      list[#list + 1] = "<realm>"
    end
  end
  return Core.scrub(s, list)
end

-- The handler's own frame (or another addon's copy of this file) must never make an error look
-- like ours, so those lines are dropped from stacks taken inside the error handler.
local function dropReporterFrames(stack)
  if not stack:find("BugReport.lua", 1, true) then return stack end
  local kept = {}
  for line in stack:gmatch("[^\n]+") do
    if not line:find("BugReport.lua", 1, true) then kept[#kept + 1] = line end
  end
  return table.concat(kept, "\n")
end

-- (Re-)encode an entry and put it at the front of recent, replacing its previous string.
function Reporter:store(entry)
  local env, st = self.env, self:state()
  local old = entry.report
  entry.report = Core.encode({
    addon = self.folder,
    version = env.version(),
    interface = env.interface(),
    build = env.build(),
    flavor = Core.flavorName(env.projectId()),
    locale = env.locale(),
    count = entry.count,
    time = env.time(),
    dev = st.dev and true or false,
    message = entry.cleanMessage,
    stack = entry.cleanStack,
  }, env.bit)
  local recent = st.recent
  if old then
    for i = #recent, 1, -1 do
      if recent[i] == old then table.remove(recent, i) end
    end
  end
  table.insert(recent, 1, entry.report)
  while #recent > MAX_RECENT do table.remove(recent) end
end

-- add: occurrences this delivery stands for (default 1).
function Reporter:capture(message, stack, source, add)
  local env = self.env
  if type(message) ~= "string" or env.issecret(message) then return end
  if type(stack) ~= "string" or env.issecret(stack) then stack = "" end
  if source == "handler" then stack = dropReporterFrames(stack) end
  if not Core.isOwnError(self.folder, message, stack) then return end

  -- Session dedupe on the raw message: repeats only bump the count.
  local entry = self.seen[message]
  if entry then
    entry.count = entry.count + (add or 1)
    self:store(entry)
    return
  end
  local blocked = message:sub(1, #BLOCKED_PREFIX) == BLOCKED_PREFIX
  entry = { count = 1, cleanMessage = self:scrub(message), cleanStack = blocked and "" or self:scrub(stack) }
  self.seen[message] = entry
  self:store(entry) -- before the prompt, so a failing prompt still leaves a copyable report
  if not self:state().never then
    self.pending = entry
    self:flush()
  end
end

-- Show the queued prompt unless in combat; PLAYER_REGEN_ENABLED calls this again.
function Reporter:flush()
  local entry = self.pending
  if not entry or self.env.inCombat() then return end
  self.pending = nil
  if self:state().never then return end
  self.env.showPrompt(self.title .. " hit an error. Help fix it?",
    function() self:guard(Reporter.showCopy, entry.report) end,
    function() end,
    function() self:guard(Reporter.setNever) end)
end

function Reporter:showCopy(report)
  self.env.showCopy(report, HINT)
end

function Reporter:setNever()
  self:state().never = true
end

-- A BugGrabber error object. The same object comes back on every repeat with a higher counter,
-- from the event and from polling; delivered[obj] remembers the counter last seen.
function Reporter:deliver(obj)
  if type(obj) ~= "table" then return end
  local counter = obj.counter
  if type(counter) ~= "number" then counter = false end
  local last = self.delivered[obj]
  -- First sighting counts once: BugGrabber keeps counters across sessions.
  local add = 1
  if last ~= nil then
    if not counter or not last or counter <= last then return end
    add = counter - last -- a poll can cover several occurrences
  end
  self.delivered[obj] = counter
  self:capture(obj.message, obj.stack, "buggrabber", add) -- never obj.locals
end

function Reporter:fromID(bg, id)
  local ok, obj = pcall(bg.GetErrorByID, bg, id)
  if ok then self:deliver(obj) end
end

-- Deliver every entry of this BugGrabber session (startup scan and polling).
function Reporter:scan(bg)
  local ok, db = pcall(bg.GetDB, bg)
  if not ok or type(db) ~= "table" then return end
  local session
  if type(bg.GetSessionId) == "function" then
    local ok2, s = pcall(bg.GetSessionId, bg)
    if ok2 then session = s end
  end
  for i = 1, #db do
    local obj = db[i]
    if type(obj) == "table" and (session == nil or obj.session == session) then self:deliver(obj) end
  end
end

function Reporter:fromBlocked(event, addonName, func)
  local env = self.env
  if env.issecret(addonName) or env.issecret(func) or addonName ~= self.folder then return end
  self:capture(string.format(BLOCKED_FORMAT, tostring(event), addonName, tostring(func)), "", "event")
end

-- BugGrabber is present: listen on every channel it might use, then scan what it already holds.
function Reporter:hookBugGrabber(bg)
  local env = self.env
  -- v12 fires this. v11 never does, even on clients where EventRegistry exists.
  local er = env.eventRegistry()
  if type(er) == "table" and type(er.RegisterCallback) == "function" and type(bg.GetErrorByID) == "function" then
    pcall(er.RegisterCallback, er, "BugGrabber.BugGrabbed",
      function(_, id) self:guard(Reporter.fromID, bg, id) end, self)
  end

  -- v11 is covered by polling alone. Never register BugGrabber_BugGrabbed (nor call
  -- setupCallbacks): any listener makes v11 believe a display addon is present, which silences
  -- its own "error detected" chat line for every addon's errors. On v12 the poll is a cheap
  -- backstop: objects already delivered at their current counter are skipped.
  env.ticker(POLL_SECONDS, function() self:guard(Reporter.scan, bg) end)

  self:guard(Reporter.scan, bg) -- errors from before Start (Start runs at PLAYER_LOGIN)
end

-- Runs inside guard. The stack is taken here so a failing debugstack can't skip prev; the
-- extra frames this adds (this file, pcall) carry no other addon's path, and capture drops
-- every BugReport.lua line, so they can't make a foreign error look like ours.
function Reporter:fromHandler(msg)
  local ok, stack = pcall(self.env.debugstack, 3)
  if not ok then stack = "" end
  self:capture(msg, stack, "handler")
end

-- No BugGrabber: chain the error handler (never swallowing errors) and catch blocked actions.
function Reporter:hookHandler()
  local env = self.env
  local prev = env.geterrorhandler()
  env.seterrorhandler(function(msg, ...)
    self:guard(Reporter.fromHandler, msg) -- nothing here can stop prev from running
    if prev then return prev(msg, ...) end
  end)
  local function onBlocked(event, addonName, func) self:guard(Reporter.fromBlocked, event, addonName, func) end
  env.registerEvent("ADDON_ACTION_BLOCKED", onBlocked)
  env.registerEvent("ADDON_ACTION_FORBIDDEN", onBlocked)
end

function Reporter:hook()
  local env = self.env
  env.registerEvent("PLAYER_REGEN_ENABLED", function() self:guard(Reporter.flush) end)
  local bg = env.bugGrabber()
  if type(bg) == "table" then
    self:hookBugGrabber(bg)
  else
    self:hookHandler()
  end
end

-- For tests (and anything else that wants to report directly).
function Reporter:Capture(message, stack, source)
  self:guard(Reporter.capture, message, stack, source)
end

-- Returns true when the caller should raise the test error.
function Reporter:runSlash(args, say)
  local cmd = string.lower(string.match(args or "", "^%s*(%S*)") or "")
  local st = self:state()
  if cmd == "" or cmd == "show" then
    if st.recent[1] then
      self:showCopy(st.recent[1])
    else
      say("No errors captured.")
    end
  elseif cmd == "dev" then
    st.dev = not st.dev
    say(self.title .. " bug reports: dev mode " .. (st.dev and "on" or "off") .. ".")
  elseif cmd == "reset" then
    st.never = false
    say(self.title .. " bug reports: prompts are back on.")
  elseif cmd == "crash" then
    if st.dev then return true end
    say("Turn on /" .. self.slash .. " bug dev first.")
  else
    say("Usage: /" .. self.slash .. " bug [show | reset | dev | crash]")
  end
  return false
end

function Reporter:HandleSlash(args, say)
  local crash = false
  local ok, err = pcall(function() crash = self:runSlash(args, say) end)
  if not ok then self:fail(err) end
  -- Raised here, in this addon's folder, so the error passes the ownership filter.
  if crash then error(self.title .. " test error") end
end

-- opts = { folder, title, slash, state = function() return savedTable end, env = optional }
function BugReport.Start(opts)
  local self = setmetatable({
    opts = opts,
    folder = opts.folder,
    title = opts.title or opts.folder,
    slash = opts.slash or string.lower(opts.folder),
    seen = {},
    delivered = setmetatable({}, { __mode = "k" }),
    spare = { never = false, dev = false, recent = {} },
    failed = false,
  }, Reporter)
  local ok, err = pcall(function()
    self.env = opts.env or buildRealEnv(opts.folder)
    self:hook()
  end)
  if not ok then self:fail(err) end
  return self
end

-- The real env: WoW globals and two small non-modal frames. Not exercised by the desktop tests.
function buildRealEnv(folder)
  local env = {}
  local handlers, eventFrame, promptFrame, copyFrame = {}, nil, nil, nil

  env.geterrorhandler = geterrorhandler
  env.seterrorhandler = seterrorhandler
  env.debugstack = debugstack
  env.bit = bit
  env.print = print
  function env.inCombat() return InCombatLockdown() and true or false end
  function env.bugGrabber() return type(BugGrabber) == "table" and BugGrabber or nil end
  function env.eventRegistry() return type(EventRegistry) == "table" and EventRegistry or nil end
  function env.issecret(v) return issecretvalue ~= nil and issecretvalue(v) and true or false end
  function env.playerName() return (UnitName("player")) end
  function env.realmNames()
    local list = {}
    local a = GetRealmName and GetRealmName()
    local b = GetNormalizedRealmName and GetNormalizedRealmName()
    if a and a ~= "" then list[#list + 1] = a end
    if b and b ~= "" then list[#list + 1] = b end
    return list
  end
  function env.version()
    local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    return get and get(folder, "Version") or "?"
  end
  function env.interface() return (select(4, GetBuildInfo())) end
  function env.build()
    local version, build = GetBuildInfo()
    return tostring(version) .. "." .. tostring(build)
  end
  function env.projectId() return WOW_PROJECT_ID end
  function env.locale() return GetLocale() end
  function env.time() return time() end
  function env.ticker(seconds, fn) return C_Timer.NewTicker(seconds, fn) end

  function env.registerEvent(event, fn)
    if not eventFrame then
      eventFrame = CreateFrame("Frame")
      eventFrame:SetScript("OnEvent", function(_, e, ...)
        local h = handlers[e]
        if h then h(e, ...) end
      end)
    end
    handlers[event] = fn
    eventFrame:RegisterEvent(event)
  end

  local function panel(width, height)
    local f = CreateFrame("Frame", nil, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:Hide()
    f:SetSize(width, height)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 150)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    if f.SetBackdrop then
      f:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
      })
    end
    return f
  end

  function env.showPrompt(text, onCopy, onNotNow, onNever)
    if not promptFrame then
      local f = panel(380, 100)
      f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
      f.text:SetPoint("TOP", f, "TOP", 0, -24)
      f.text:SetWidth(340)
      local function add(label, x, key)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(110, 22)
        b:SetPoint("BOTTOM", f, "BOTTOM", x, 18)
        b:SetText(label)
        b:SetScript("OnClick", function()
          f:Hide()
          if f[key] then f[key]() end
        end)
      end
      add("Copy report", -115, "onCopy")
      add("Not now", 0, "onNotNow")
      add("Don't ask again", 115, "onNever")
      promptFrame = f
    end
    promptFrame.onCopy, promptFrame.onNotNow, promptFrame.onNever = onCopy, onNotNow, onNever
    promptFrame.text:SetText(text)
    promptFrame:Show()
  end

  function env.showCopy(text, hint)
    if not copyFrame then
      local f = panel(460, 170)
      f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
      f.hint:SetPoint("TOP", f, "TOP", 0, -22)
      local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
      close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)
      local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
      scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -44)
      scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -38, 18)
      local box = CreateFrame("EditBox", nil, scroll)
      box:SetMultiLine(true)
      box:SetMaxLetters(0)
      box:SetAutoFocus(false)
      box:SetFontObject(ChatFontNormal)
      box:SetWidth(400)
      box:SetScript("OnEscapePressed", function() f:Hide() end)
      -- Read-only: typing puts the report back and re-selects it.
      box:SetScript("OnTextChanged", function(b, userInput)
        if userInput then
          b:SetText(f.report or "")
          b:HighlightText()
        end
      end)
      scroll:SetScrollChild(box)
      f:SetScript("OnHide", function() box:ClearFocus() end)
      f.box = box
      copyFrame = f
    end
    copyFrame.report = text
    copyFrame.hint:SetText(hint)
    copyFrame:Show()
    copyFrame.box:SetText(text)
    copyFrame.box:SetFocus()
    copyFrame.box:HighlightText()
  end

  return env
end
