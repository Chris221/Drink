-- Tooltip parsing in every client language, from real tooltip lines (tests/locale_tooltips.lua).
local ns = {}
load_addon(ns, "Drink/Logic.lua")
load_addon(ns, "Drink/Drinks.lua")
local D = ns.Drinks

local ROWS = dofile("tests/locale_tooltips.lua")

test("locale: every harvested tooltip line parses to the same drink in all languages", function()
  local bad = {}
  for _, row in ipairs(ROWS) do
    local id, line, want = row[1], row[2], row[3]
    local got = D.ParseTooltip({ "Item", line })
    local ok = (got == nil and want == nil)
      or (got and want and got.mana == want.mana and got.pct == want.pct and got.seconds == want.seconds)
    if not ok then
      bad[#bad + 1] = id .. "  got " .. (got and ("mana=" .. tostring(got.mana) .. " pct=" .. tostring(got.pct)
        .. " seconds=" .. tostring(got.seconds)) or "nil") .. "\n    " .. line
    end
  end
  eq(#bad, 0, "\n  " .. table.concat(bad, "\n  "))
  truthy(#ROWS > 150, "fixture file loaded")
end)

test("locale: thousands separators as each language writes them", function()
  local cases = {
    { "Use: Restores 1,344,000 mana over 20 sec. Must remain seated while drinking.", 1344000 },
    { "Benutzen: Stellt im Verlauf von 20 Sek. 1.344.000 Mana wieder her. Ihr müsst beim Trinken sitzen bleiben.", 1344000 },
    { "Utilise: Rend 1\194\160344\194\160000 points de mana en 20 s. Vous devez rester assis pendant que vous buvez.", 1344000 },
    { "Utilise: Rend 1\226\128\175344\226\128\175000 points de mana en 20 s. Vous devez rester assis pendant que vous buvez.", 1344000 },
    { "Использование: Восполняет 1 344 000 ед. маны за 20 сек. Действие прерывается, если встать с места.", 1344000 },
    { "Use: Restores 151.2 mana over 18 sec. Must remain seated while drinking.", 151 },
    { "Uso: Restaura 151,2 p. de maná durante 18 s. Debes permanecer sentado mientras bebes.", 151 },
  }
  for _, c in ipairs(cases) do
    local got = D.ParseTooltip({ c[1] })
    eq(got and got.mana, c[2], c[1])
  end
end)

test("locale: conjured items by the game's own label", function()
  eq(D.IsConjured("Herbeigezaubertes Kristallwasser", { "Herbeigezaubertes Kristallwasser", "Herbeigezauberter Gegenstand" },
    "Herbeigezauberter Gegenstand"), true)
  eq(D.IsConjured("Сотворенная вода", { "Сотворенная вода", "Сотворенный предмет" }, "Сотворенный предмет"), true)
  eq(D.IsConjured("Erfrischendes Quellwasser", { "Erfrischendes Quellwasser" }, "Herbeigezauberter Gegenstand"), false)
end)

test("locale: Italian clients on Classic show English text, which still parses", function()
  eq(D.ParseTooltip({ "Usa: Restores 4200 mana over 30 sec.  Must remain seated while drinking." }), { mana = 4200, seconds = 30 })
end)

test("locale: Korean puts the amount after the word for mana; health and mana amounts differ", function()
  eq(D.ParseTooltip({ "사용 효과: 20초에 걸쳐 생명력을 50%만큼, 마나를 100%만큼 회복합니다. 음식을 먹으려면 앉아 있어야 합니다." }),
    { pct = 100, seconds = 20 })
  eq(D.ParseTooltip({ "사용 효과: 30초에 걸쳐 2148의 생명력과 4410의 마나를 회복합니다. 음식을 먹으려면 앉아 있어야 합니다." }),
    { mana = 4410, seconds = 30 })
end)
