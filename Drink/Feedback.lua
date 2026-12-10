-- A one-time note for players whose game isn't in English: Drink reads tooltips and buffs in
-- their language, but I can't test every language myself, so ask them to tell me what breaks.
local ADDON, ns = ...

local Feedback = {}
ns.Feedback = Feedback

local ISSUES = "github.com/Chris221/Drink/issues"

local MESSAGES = {
  deDE = "Drink wurde auf Englisch entwickelt und in deiner Spielsprache kaum getestet. Wenn etwas nicht klappt (z. B. ein Getränk wird nicht erkannt), sag mir bitte Bescheid, ich behebe es gern: ",
  frFR = "Drink a été conçu en anglais et peu testé dans la langue de votre jeu. Si quelque chose ne fonctionne pas (une boisson non reconnue, par exemple), dites-le-moi, je serai ravi de le corriger : ",
  esES = "Drink se creó en inglés y apenas se ha probado en el idioma de tu juego. Si algo no funciona (por ejemplo, una bebida que no reconoce), avísame y lo arreglaré con gusto: ",
  esMX = "Drink se creó en inglés y apenas se ha probado en el idioma de tu juego. Si algo no funciona (por ejemplo, una bebida que no reconoce), avísame y lo arreglaré con gusto: ",
  ptBR = "O Drink foi feito em inglês e quase não foi testado no idioma do seu jogo. Se algo não funcionar (por exemplo, uma bebida não reconhecida), me avise que terei prazer em corrigir: ",
  itIT = "Drink è stato creato in inglese e poco testato nella lingua del tuo gioco. Se qualcosa non funziona (ad esempio una bevanda non riconosciuta), fammelo sapere e lo sistemerò volentieri: ",
  ruRU = "Drink создан на английском и почти не проверялся на языке вашего клиента. Если что-то не работает (например, напиток не распознаётся), напишите мне, я с радостью это исправлю: ",
  koKR = "Drink는 영어로 만들어졌고 사용 중인 게임 언어로는 거의 테스트되지 않았습니다. 음료를 인식하지 못하는 등 문제가 있으면 알려 주세요. 기꺼이 고치겠습니다: ",
  zhCN = "Drink 以英文开发，尚未在你的游戏语言中充分测试。如果有任何问题（例如无法识别某种饮料），请告诉我，我很乐意修复：",
  zhTW = "Drink 以英文開發，尚未在你的遊戲語言中充分測試。如果有任何問題（例如無法辨識某種飲料），請告訴我，我很樂意修正：",
}
local ENGLISH = "Drink was written in English and has had little testing in your game's language. If anything doesn't work (a drink it doesn't recognize, say), please tell me, I'd love to fix it: "

-- The note for this game language, or nil for English clients.
function Feedback.Message(locale)
  if locale == nil or locale == "enUS" or locale == "enGB" then return nil end
  return "|cff33ccffDrink|r: " .. (MESSAGES[locale] or ENGLISH) .. ISSUES
end

-- Shows the note once per account. store: a table saved account-wide (AceDB's db.global).
function Feedback.ShowOnce(store, locale, say)
  if type(store) ~= "table" or store.localeFeedbackShown then return false end
  local msg = Feedback.Message(locale)
  if not msg then return false end
  store.localeFeedbackShown = true
  say(msg)
  return true
end
