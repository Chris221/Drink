-- Canonical copy lives in Chris221/Drink. Copy verbatim into other addons; do not edit there.
-- Pure helpers that turn an addon error into a pasteable "!CSBug:1:" report string.
-- No WoW API calls here; `bit` is passed in so this also runs under plain Lua in tests.
local ADDON, ns = ...
local Core = {}
ns.BugReportCore = Core

local MAX_MESSAGE = 1000
local MAX_STACK = 4000

local crcTable

local function buildCrcTable(bit)
  local t = {}
  for i = 0, 255 do
    local c = i
    for _ = 1, 8 do
      if bit.band(c, 1) == 1 then
        c = bit.bxor(bit.rshift(c, 1), 0xEDB88320)
      else
        c = bit.rshift(c, 1)
      end
    end
    t[i] = c
  end
  return t
end

-- CRC32 (IEEE) as 8 lowercase hex chars. WoW's bit ops return signed values, hence the modulo.
function Core.crc32(s, bit)
  if not crcTable then crcTable = buildCrcTable(bit) end
  local c = 0xFFFFFFFF
  for i = 1, #s do
    local idx = bit.band(bit.bxor(c, s:byte(i)), 0xFF)
    c = bit.bxor(crcTable[idx], bit.rshift(c, 8))
  end
  c = bit.bxor(c, 0xFFFFFFFF)
  return string.format("%08x", c % 4294967296)
end

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

function Core.base64(s)
  local out = {}
  for i = 1, #s, 3 do
    local a, b, c = s:byte(i, i + 2)
    local n = a * 65536 + (b or 0) * 256 + (c or 0)
    local c1 = math.floor(n / 262144) % 64
    local c2 = math.floor(n / 4096) % 64
    local c3 = math.floor(n / 64) % 64
    local c4 = n % 64
    out[#out + 1] = B64:sub(c1 + 1, c1 + 1) .. B64:sub(c2 + 1, c2 + 1)
      .. (b and B64:sub(c3 + 1, c3 + 1) or "=")
      .. (c and B64:sub(c4 + 1, c4 + 1) or "=")
  end
  return table.concat(out)
end

-- Cut to at most maxBytes without leaving a partial UTF-8 sequence at the end.
function Core.truncateUtf8(s, maxBytes)
  if #s <= maxBytes then return s end
  local cut = maxBytes
  -- While the first dropped byte is a continuation byte, we are mid-character: back off.
  while cut > 0 do
    local nextByte = s:byte(cut + 1)
    if nextByte and nextByte >= 0x80 and nextByte <= 0xBF then
      cut = cut - 1
    else
      break
    end
  end
  return s:sub(1, cut)
end

-- pairs is a flat list {find1, repl1, find2, repl2, ...}. Empty/nil finds are skipped,
-- longest find goes first, matching and replacement are plain text.
function Core.scrub(s, pairs)
  local list = {}
  if pairs then
    for i = 1, #pairs, 2 do
      local find, repl = pairs[i], pairs[i + 1]
      if find and find ~= "" then list[#list + 1] = { find, repl or "" } end
    end
  end
  table.sort(list, function(a, b) return #a[1] > #b[1] end)
  for _, p in ipairs(list) do
    local find, repl = p[1], p[2]
    local out, pos = {}, 1
    while true do
      local i, j = s:find(find, pos, true)
      if not i then break end
      out[#out + 1] = s:sub(pos, i - 1)
      out[#out + 1] = repl
      pos = j + 1
    end
    out[#out + 1] = s:sub(pos)
    s = table.concat(out)
  end
  return s
end

function Core.isOwnError(folder, message, stack)
  local needles = {
    "AddOns/" .. folder .. "/",
    "AddOns\\" .. folder .. "\\",
    "AddOn '" .. folder .. "'",
  }
  for _, text in ipairs({ message or "", stack or "" }) do
    for _, needle in ipairs(needles) do
      if text:find(needle, 1, true) then return true end
    end
  end
  return false
end

local FLAVORS = { [1] = "retail", [2] = "classic_era", [5] = "tbc", [11] = "wrath", [14] = "cata", [19] = "mists" }

function Core.flavorName(projectId)
  return FLAVORS[projectId or 0] or ("p" .. tostring(projectId or 0))
end

function Core.encode(f, bit)
  local message = (tostring(f.message or ""):gsub("\r?\n", " "))
  message = Core.truncateUtf8(message, MAX_MESSAGE)
  local stack = Core.truncateUtf8(tostring(f.stack or ""), MAX_STACK)
  local header = {
    "addon=" .. tostring(f.addon),
    "version=" .. tostring(f.version),
    "interface=" .. tostring(f.interface),
    "build=" .. tostring(f.build),
    "flavor=" .. tostring(f.flavor),
    "locale=" .. tostring(f.locale),
    "count=" .. tostring(f.count),
    "time=" .. tostring(f.time),
    "dev=" .. (f.dev and "1" or "0"),
    "message=" .. message,
  }
  local payload = table.concat(header, "\n") .. "\n\n" .. stack
  return "!CSBug:1:" .. Core.base64(payload) .. ":" .. Core.crc32(payload, bit)
end
