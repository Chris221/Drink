local _, ns = ...
-- The English source doubles as the fallback. Only keep the active client column.
local columns = { deDE = 1, frFR = 2, esES = 3, esMX = 3, ptBR = 4, itIT = 5,
                  ruRU = 6, koKR = 7, zhCN = 8, zhTW = 9 }
local column = GetLocale and columns[GetLocale()]
local strings = {}
function ns.L(key) return strings[key] or key end
if not column then return end
ns.localized = true
local L = ns.L
function ns.HasTranslation(key) return strings[key] ~= nil end
local function add(key, ...)
  strings[key] = select(column, ...)
end

-- English, German, French, Spanish, Portuguese, Italian, Russian, Korean, Simplified and Traditional Chinese
add("Favorite", "Favorit", "Favori", "Favorita", "Favorita", "Preferita", "Избранное", "선호 음료", "首选", "首選")
add("Smallest full refill", "Kleinste volle Auffüllung", "Plus petite recharge suffisante", "Recarga completa mínima", "Menor recarga completa", "Ricarica completa minima", "Минимум для полного восстановления", "가득 채우는 최소량", "足够回满的最小用量", "足以回滿的最小用量")
add("Best available recovery", "Beste verfügbare Regeneration", "Meilleure récupération disponible", "Mejor recuperación disponible", "Melhor recuperação disponível", "Recupero migliore disponibile", "Лучшее восстановление", "최대 회복량", "最佳可用恢复量", "最佳可用恢復量")
add("Drinking", "Trinke", "Je bois", "Bebiendo", "Bebendo", "Sto bevendo", "Пью", "마시는 중", "喝水中", "喝水中")
add("Ready", "Bereit", "Prêt", "Listo", "Pronto", "Pronto", "Готово", "준비 완료", "准备就绪", "準備就緒")
add("Full", "Voll", "Plein", "Lleno", "Cheio", "Pieno", "Полная мана", "가득 참", "回满", "回滿")
add("Mana", "Mana", "Mana", "Maná", "Mana", "Mana", "Мана", "마나", "法力", "法力")
add("pulls", "Kämpfe", "combats", "combates", "combates", "scontri", "боёв", "전투", "场战斗", "場戰鬥")
add("pull", "Kampf", "combat", "combate", "combate", "scontro", "бой", "전투", "场战斗", "場戰鬥")
add("Between pulls", "Kampfpause", "Entre les combats", "Entre combates", "Entre combates", "Tra gli scontri", "Между боями", "전투 간격", "战斗间隔", "戰鬥間隔")
add("Recent runs", "Letzte Besuche", "Dernières sorties", "Últimas partidas", "Últimas incursões", "Ultime sessioni", "Недавние походы", "최근 기록", "近期记录", "近期紀錄")
add("No runs yet", "Noch keine Besuche", "Aucune sortie", "Sin registros", "Sem registros", "Nessun dato", "Нет записей", "기록 없음", "暂无记录", "暫無紀錄")
add("Average", "Durchschnitt", "Moyenne", "Media", "Média", "Media", "В среднем", "평균", "平均", "平均")
add("Interrupted", "Unterbrochen", "Interruptions", "Interrupciones", "Interrupções", "Interruzioni", "Прервано", "중단", "中断", "中斷")
add("Remaining", "Übrig", "Restant", "Restantes", "Restantes", "Rimaste", "Осталось", "남음", "剩余", "剩餘")
add("Drinks", "Getränke", "Boissons", "Bebidas", "Bebidas", "Bevande", "Напитки", "음료", "饮料", "飲料")
add("STOCK UP", "AUFFÜLLEN", "FAIRE LE PLEIN", "REPÓN", "REABASTEÇA", "FAI SCORTA", "ПОПОЛНИТЕ ЗАПАС", "보충 필요", "请补货", "請補貨")
add("you're good", "reicht", "stock suffisant", "suficiente", "suficiente", "scorta sufficiente", "хватит", "충분함", "充足", "充足")
add("PULL - stand up!", "KAMPF – aufstehen!", "COMBAT – debout !", "¡COMBATE, levántate!", "COMBATE! Levante!", "SCONTRO! Alzati!", "БОЙ! Вставайте!", "전투 시작! 일어나세요!", "开怪了，快起身！", "開怪了，快起身！")
add("Top up?", "Auffüllen?", "Faire le plein ?", "¿Recargar?", "Completar?", "Ricaricare?", "Восполнить?", "채울까요?", "补充一下？", "補充一下？")
add("Drink soon", "Bald trinken", "Boire bientôt", "Bebe pronto", "Beba em breve", "Bevi presto", "Скоро пора пить", "곧 마시세요", "该喝水了", "該喝水了")
add("DRINK!", "TRINKEN!", "BUVEZ !", "¡BEBE!", "BEBA!", "BEVI!", "ПЕЙТЕ!", "마시세요!", "快喝水！", "快喝水！")
add("Drink button", "Trinktaste", "Bouton de boisson", "Botón para beber", "Botão de bebida", "Pulsante bevanda", "Кнопка питья", "음료 버튼", "喝水按钮", "喝水按鈕")
add("Use recommended drink", "Empfohlenes Getränk benutzen", "Boire la boisson conseillée", "Usar bebida recomendada", "Usar bebida recomendada", "Usa bevanda consigliata", "Выпить рекомендованный напиток", "추천 음료 사용", "使用推荐饮料", "使用推薦飲料")
add("Could I get some water please?", "Hättest du bitte etwas Wasser für mich?", "Pourrais-je avoir de l’eau, s’il te plaît ?", "¿Me das agua, por favor?", "Pode me dar água, por favor?", "Mi daresti dell’acqua, per favore?", "Можно воды, пожалуйста?", "물 좀 부탁드려도 될까요?", "能给我一些水吗？谢谢！", "能給我一些水嗎？謝謝！")
add("Alert", "Warnung", "Alerte", "Alerta", "Alerta", "Avviso", "Оповещение", "알림", "提醒", "提醒")
add("Tiers", "Stufen", "Niveaux", "Niveles", "Níveis", "Livelli", "Уровни", "단계", "分级", "分級")
add("Announcements", "Ansagen", "Annonces", "Anuncios", "Anúncios", "Annunci", "Объявления", "알림 메시지", "通报", "通報")
add("Presets", "Voreinstellungen", "Préréglages", "Ajustes", "Predefinições", "Preimpostazioni", "Наборы", "프리셋", "预设", "預設")
add("Minimal", "Minimal", "Minimal", "Mínimo", "Mínimo", "Minimo", "Минимум", "최소", "精简", "精簡")
add("Dungeon Healer", "Dungeonheiler", "Soigneur en donjon", "Sanador de mazmorra", "Cura em masmorras", "Guaritore in spedizione", "Лекарь в подземелье", "던전 힐러", "副本治疗", "副本治療")
add("Solo Leveling", "Solo leveln", "Progression solo", "Subir de nivel en solitario", "Evolução solo", "Livellamento in solitaria", "Прокачка в одиночку", "혼자 레벨 올리기", "单人练级", "單人練級")
add("Restore custom", "Eigene wiederherstellen", "Restaurer mes réglages", "Restaurar mis ajustes", "Restaurar meus ajustes", "Ripristina personalizzate", "Вернуть свои настройки", "사용자 설정 복원", "恢复自定义", "還原自訂")
add("Preview full experience", "Ablauf testen", "Aperçu complet", "Vista previa completa", "Prévia completa", "Anteprima completa", "Полный просмотр", "전체 미리 보기", "完整预览", "完整預覽")
add("Reset positions", "Positionen zurücksetzen", "Réinitialiser les positions", "Restablecer posiciones", "Redefinir posições", "Ripristina posizioni", "Сбросить позиции", "위치 초기화", "重置位置", "重設位置")
add("Drinking progress", "Trinkfortschritt", "Progression", "Progreso al beber", "Progresso ao beber", "Progresso bevuta", "Шкала питья", "음료 진행률", "喝水进度", "喝水進度")
add("Chime when ready", "Ton bei Bereitschaft", "Son quand prêt", "Sonido al estar listo", "Som ao ficar pronto", "Suono quando pronto", "Сигнал готовности", "준비 완료 소리", "就绪提示音", "就緒提示音")
add("Quiet solo and repeated reminders", "Solo und bei Wiederholung weniger Hinweise", "Moins de rappels en solo et de répétitions", "Reducir avisos en solitario y repetidos", "Reduzir lembretes solo e repetidos", "Riduci avvisi in solitaria e ripetuti", "Реже напоминать в одиночку и при повторах", "혼자일 때 및 반복 알림 줄이기", "减少单人和重复提醒", "減少單人和重複提醒")
add("Estimate pulls remaining", "Verbleibende Kämpfe schätzen", "Estimer les combats restants", "Estimar combates restantes", "Estimar combates restantes", "Stima scontri rimanenti", "Оценивать запас боёв", "남은 전투 횟수 예상", "估算剩余战斗次数", "估算剩餘戰鬥次數")
add("Icon only", "Nur Symbol", "Icône seule", "Solo icono", "Só ícone", "Solo icona", "Только значок", "아이콘만", "仅图标", "僅圖示")
add("Show alert when combat ends", "Warnung nach dem Kampf", "Alerte après le combat", "Avisar tras el combate", "Avisar após o combate", "Avviso a fine scontro", "Оповещать после боя", "전투 종료 시 알림", "战斗结束时提醒", "戰鬥結束時提醒")
add("Skip fights under (sec)", "Mindestkampfdauer (s)", "Durée minimale (s)", "Duración mínima (s)", "Duração mínima (s)", "Durata minima (s)", "Мин. длительность боя (с)", "최소 전투 시간(초)", "最短战斗时间（秒）", "最短戰鬥時間（秒）")
add("No alert at 100% mana", "Stumm bei vollem Mana", "Silence à 100 %", "Silencio al 100 %", "Silêncio a 100%", "Silenzio al 100%", "Без сигнала при 100%", "마나 100%일 때 끄기", "满蓝时不提醒", "滿藍時不提醒")
add("Only when in a group", "Nur in Gruppen", "En groupe uniquement", "Solo en grupo", "Só em grupo", "Solo in gruppo", "Только в группе", "파티에서만", "仅组队时", "僅組隊時")
add("No alerts in battlegrounds or arenas", "Keine Warnungen auf Schlachtfeldern oder in Arenen", "Aucune alerte en champ de bataille ou arène", "Sin avisos en campos de batalla o arenas", "Sem avisos em campos de batalha ou arenas", "Niente avvisi in campi di battaglia o arene", "Без оповещений на полях боя и аренах", "전장 및 투기장에서 끄기", "战场和竞技场不提醒", "戰場和競技場不提醒")
add("Wait until the whole group is out of combat", "Warten, bis alle außer Kampf sind", "Attendre la fin du combat du groupe", "Esperar a que todo el grupo salga de combate", "Esperar o grupo sair de combate", "Attendi che il gruppo esca dal combattimento", "Ждать выхода всей группы из боя", "모든 파티원 전투 종료까지 대기", "等待全队脱战", "等待全隊脫戰")
add("Give up waiting after (sec)", "Max. Wartezeit (s)", "Attente maximale (s)", "Espera máxima (s)", "Espera máxima (s)", "Attesa massima (s)", "Макс. ожидание (с)", "최대 대기 시간(초)", "最长等待（秒）", "最長等待（秒）")
add("Lock alert and drink button", "Warnung und Taste sperren", "Verrouiller alerte et bouton", "Bloquear alerta y botón", "Travar alerta e botão", "Blocca avviso e pulsante", "Закрепить оповещение и кнопку", "알림과 음료 버튼 잠금", "锁定提醒和喝水按钮", "鎖定提醒和喝水按鈕")
add("Warn me if the group pulls while I'm drinking", "Bei Kampfbeginn während des Trinkens warnen", "Alerte si le groupe engage pendant la boisson", "Avisar si el grupo entra en combate mientras bebo", "Avisar se o grupo entrar em combate enquanto bebo", "Avvisa se il gruppo attacca mentre bevo", "Сообщить о начале боя во время питья", "마시는 중 파티 전투 시작 알림", "喝水时队伍开怪则提醒", "喝水時隊伍開怪則提醒")
add("In bear or cat form, only alert when mana is low", "In Tiergestalt nur bei wenig Mana warnen", "En ours ou félin, alerter si mana bas", "En oso o felino, solo avisar con poco maná", "Em forma de urso ou felino, só com pouca mana", "In forma felina o d’orso solo con mana basso", "В облике медведя или кошки только при нехватке маны", "곰이나 표범일 때 마나 부족만 알림", "熊或猎豹形态下仅低法力时提醒", "熊或獵豹形態下僅低法力時提醒")
add("Alert scale", "Warnungsgröße", "Échelle de l’alerte", "Escala de alerta", "Escala do alerta", "Scala avviso", "Масштаб", "알림 크기", "提醒缩放", "提醒縮放")
add("FYI", "Hinweis", "Info", "Info", "Info", "Info", "Информация", "안내", "提示", "提示")
add("Heads-up", "Vorwarnung", "Attention", "Aviso", "Aviso", "Attenzione", "Внимание", "주의", "注意", "注意")
add("Low", "Niedrig", "Faible", "Bajo", "Baixo", "Basso", "Мало", "부족", "低", "低")
add("CRITICAL", "KRITISCH", "CRITIQUE", "CRÍTICO", "CRÍTICO", "CRITICO", "КРИТИЧНО", "위험", "危急", "危急")
add("Enabled", "Aktiv", "Activé", "Activado", "Ativado", "Attivo", "Включено", "사용", "启用", "啟用")
add("Seconds on screen", "Anzeigedauer (s)", "Durée à l’écran (s)", "Segundos en pantalla", "Segundos na tela", "Secondi sullo schermo", "На экране (с)", "표시 시간(초)", "显示秒数", "顯示秒數")
add("Font size", "Schriftgröße", "Taille du texte", "Tamaño de letra", "Tamanho da fonte", "Dimensione carattere", "Размер шрифта", "글자 크기", "字号", "字級")
add("Font", "Schrift", "Police", "Fuente", "Fonte", "Carattere", "Шрифт", "글꼴", "字体", "字型")
add("Default", "Standard", "Par défaut", "Predeterminado", "Padrão", "Predefinito", "Стандарт", "기본", "默认", "預設")
add("Number font", "Ziffernschrift", "Police des nombres", "Fuente numérica", "Fonte numérica", "Carattere numerico", "Шрифт цифр", "숫자 글꼴", "数字字体", "數字字型")
add("Sound", "Ton", "Son", "Sonido", "Som", "Suono", "Звук", "소리", "声音", "音效")
add("Chime", "Glockenton", "Carillon", "Campana", "Sino", "Campanello", "Звонок", "알림음", "铃声", "鈴聲")
add("Ready check", "Bereitschaftscheck", "Appel", "Confirmar asistencia", "Verificação", "Appello", "Проверка готовности", "전투 준비 확인", "就位确认", "準備確認")
add("Raid warning", "Schlachtzugswarnung", "Alerte de raid", "Aviso de banda", "Aviso de raide", "Avviso incursione", "Объявление рейду", "공격대 경보", "团队警报", "團隊警報")
add("Alert text", "Warntext", "Texte d’alerte", "Texto de alerta", "Texto do alerta", "Testo avviso", "Текст оповещения", "알림 문구", "提醒文字", "提醒文字")
add("Test", "Test", "Tester", "Probar", "Testar", "Prova", "Проверка", "테스트", "测试", "測試")
add("Play sound", "Ton abspielen", "Jouer un son", "Reproducir sonido", "Tocar som", "Riproduci suono", "Воспроизвести звук", "소리 재생", "播放声音", "播放音效")
add("Flash intensity", "Blitzstärke", "Intensité du flash", "Intensidad del destello", "Intensidade do brilho", "Intensità lampo", "Яркость вспышки", "섬광 강도", "闪烁强度", "閃爍強度")
add("Red screen-edge flash", "Roter Bildschirmrand", "Bords rouges", "Destello rojo", "Bordas vermelhas", "Bordi rossi", "Красные края экрана", "화면 가장자리 빨간 섬광", "屏幕边缘红光", "螢幕邊緣紅光")
add("Prefix for messages others see", "Präfix für ausgehende Nachrichten", "Préfixe des messages envoyés", "Prefijo de mensajes enviados", "Prefixo das mensagens enviadas", "Prefisso dei messaggi inviati", "Префикс исходящих сообщений", "보내는 메시지 접두사", "对外消息前缀", "對外訊息前綴")
add("Only announce in dungeons and raids", "Nur in Dungeons und Schlachtzügen ansagen", "Annoncer en donjon et raid uniquement", "Anunciar solo en mazmorras y bandas", "Anunciar só em masmorras e raides", "Annuncia solo in spedizioni e incursioni", "Объявлять только в подземельях и рейдах", "던전과 공격대에서만 알림", "仅在地下城和团本通报", "僅在地城和團隊副本通報")
add("When I start drinking", "Beim Trinkbeginn", "Quand je commence à boire", "Al empezar a beber", "Ao começar a beber", "Quando inizio a bere", "Когда начинаю пить", "마시기 시작할 때", "开始喝水时", "開始喝水時")
add("Drink buff names (one per line)", "Trinkeffekte (einer pro Zeile)", "Effets de boisson (un par ligne)", "Beneficios de bebida (uno por línea)", "Efeitos de bebida (um por linha)", "Benefici bevanda (uno per riga)", "Эффекты питья (по одному в строке)", "음료 효과 이름(한 줄에 하나)", "喝水增益名称（每行一个）", "喝水增益名稱（每行一個）")
add("End-of-fight mana report", "Manabericht nach Kampfende", "Rapport de mana après combat", "Informe de maná tras el combate", "Relatório de mana após combate", "Rapporto mana a fine scontro", "Отчёт о мане после боя", "전투 종료 시 마나 보고", "战后法力报告", "戰後法力報告")
add("Ready when I stand up", "Bereit beim Aufstehen", "Prêt au lever", "Listo al levantarme", "Pronto ao levantar", "Pronto quando mi alzo", "Готовность при вставании", "일어날 때 준비 알림", "起身时通报就绪", "起身時通報就緒")
add("Channel", "Kanal", "Canal", "Canal", "Canal", "Canale", "Канал", "채널", "频道", "頻道")
add("Auto", "Automatisch", "Auto", "Automático", "Automático", "Automatico", "Авто", "자동", "自动", "自動")
add("Instance", "Instanz", "Instance", "Instancia", "Instância", "Istanza", "Подземелье", "인스턴스", "副本", "副本")
add("Raid", "Schlachtzug", "Raid", "Banda", "Raide", "Incursione", "Рейд", "공격대", "团队", "團隊")
add("Party", "Gruppe", "Groupe", "Grupo", "Grupo", "Gruppo", "Группа", "파티", "小队", "隊伍")
add("Off", "Aus", "Désactivé", "Desactivado", "Desativado", "Disattivato", "Выкл.", "끄기", "关闭", "關閉")
add("Solo: only I see it", "Solo: nur für mich", "Solo : moi seul", "Solo: solo para mí", "Solo: só para mim", "Solo: solo per me", "В одиночку: себе", "혼자일 때 나만 보기", "单人时仅自己可见", "單人時僅自己可見")
add("Only when mana is below %", "Nur unter Mana %", "Seulement sous % de mana", "Solo con maná inferior a %", "Só abaixo de % de mana", "Solo sotto % di mana", "Только при мане ниже %", "마나 % 미만일 때만", "仅当法力低于 %", "僅當法力低於 %")
add("Only at this mana % or more", "Mindestens % Mana", "Mana minimum (%)", "Maná mínimo (%)", "Mana mínima (%)", "Mana minimo (%)", "Мин. мана (%)", "최소 마나(%)", "最低法力 %", "最低法力 %")
add("Message", "Nachricht", "Message", "Mensaje", "Mensagem", "Messaggio", "Сообщение", "메시지", "消息", "訊息")
add("Preview (prints locally)", "Vorschau (lokal)", "Aperçu local", "Vista previa local", "Prévia local", "Anteprima locale", "Просмотр у себя", "미리 보기(나만)", "本地预览", "本機預覽")
add("Min seconds between posts", "Mindestabstand (s)", "Intervalle minimal (s)", "Intervalo mínimo (s)", "Intervalo mínimo (s)", "Intervallo minimo (s)", "Мин. интервал (с)", "최소 전송 간격(초)", "最短发送间隔（秒）", "最短發送間隔（秒）")
add("Drink recommendation", "Getränkeempfehlung", "Boisson conseillée", "Bebida recomendada", "Bebida recomendada", "Bevanda consigliata", "Рекомендация напитка", "음료 추천", "饮料推荐", "飲料推薦")
add("Recommend a drink after combat", "Nach dem Kampf Getränk empfehlen", "Conseiller une boisson après le combat", "Recomendar bebida tras el combate", "Recomendar bebida após combate", "Consiglia bevanda dopo lo scontro", "Рекомендовать напиток после боя", "전투 후 음료 추천", "战后推荐饮料", "戰後推薦飲料")
add("Button visible for (sec)", "Taste sichtbar (s)", "Durée du bouton (s)", "Botón visible (s)", "Botão visível (s)", "Pulsante visibile (s)", "Время показа кнопки (с)", "버튼 표시 시간(초)", "按钮显示时间（秒）", "按鈕顯示時間（秒）")
add("Favorite drink (name or item ID)", "Lieblingsgetränk (Name oder ID)", "Boisson favorite (nom ou ID)", "Bebida favorita (nombre o ID)", "Bebida favorita (nome ou ID)", "Bevanda preferita (nome o ID)", "Любимый напиток (название или ID)", "선호 음료(이름 또는 ID)", "首选饮料（名称或物品ID）", "首選飲料（名稱或物品ID）")
add("Prefer mage water", "Magierwasser bevorzugen", "Préférer l’eau de mage", "Preferir agua de mago", "Preferir água de mago", "Preferisci acqua del mago", "Предпочитать воду мага", "마법사 물 우선", "优先法师水", "優先法師水")
add("Factor in time between pulls", "Kampfpausen berücksichtigen", "Tenir compte du temps entre les combats", "Considerar pausas entre combates", "Considerar pausas entre combates", "Considera pause tra scontri", "Учитывать паузы между боями", "전투 간격 고려", "考虑战斗间隔", "考慮戰鬥間隔")
add("When I start drinking, tell me how long it takes", "Beim Trinken Dauer anzeigen", "Indiquer la durée dès que je bois", "Mostrar duración al empezar a beber", "Mostrar duração ao começar a beber", "Mostra durata quando inizio a bere", "При начале питья показать время восстановления", "마시기 시작할 때 소요 시간 표시", "开始喝水时显示所需时间", "開始喝水時顯示所需時間")
add("Button size", "Tastengröße", "Taille du bouton", "Tamaño del botón", "Tamanho do botão", "Dimensione pulsante", "Размер кнопки", "버튼 크기", "按钮大小", "按鈕大小")
add("Manual drink values (name or item ID = mana[, seconds])", "Manuell: Name oder ID = Mana[, Sekunden]", "Manuel : nom ou ID = mana[, secondes]", "Manual: nombre o ID = maná[, segundos]", "Manual: nome ou ID = mana[, segundos]", "Manuale: nome o ID = mana[, secondi]", "Вручную: название или ID = мана[, секунды]", "수동 입력: 이름 또는 ID = 마나[, 초]", "手动设置：名称或ID = 法力[, 秒数]", "手動設定：名稱或ID = 法力[, 秒數]")
add("Test recommendation", "Empfehlung testen", "Tester la suggestion", "Probar recomendación", "Testar recomendação", "Prova consiglio", "Проверить рекомендацию", "추천 테스트", "测试推荐", "測試推薦")
add("Ask a mage for water", "Magier um Wasser bitten", "Demander de l’eau à un mage", "Pedir agua a un mago", "Pedir água a um mago", "Chiedi acqua a un mago", "Попросить воды у мага", "마법사에게 물 요청", "向法师要水", "向法師要水")
add("Offer a button when stock is low", "Taste bei geringem Vorrat zeigen", "Bouton si stock faible", "Mostrar botón con pocas bebidas", "Exibir botão com estoque baixo", "Mostra pulsante con poche scorte", "Показать кнопку при малом запасе", "재고 부족 시 버튼 표시", "库存不足时显示按钮", "存量不足時顯示按鈕")
add("Also offer if I have no mage water", "Auch ohne Magierwasser anzeigen", "Afficher aussi sans eau de mage", "También si no tengo agua de mago", "Também se não tiver água de mago", "Anche senza acqua del mago", "Также при отсутствии воды мага", "마법사 물이 없을 때도 표시", "没有法师水时也显示", "沒有法師水時也顯示")
add("Ask by", "Anfrage per", "Demander via", "Pedir por", "Pedir por", "Chiedi tramite", "Как просить", "요청 방식", "请求方式", "請求方式")
add("Whisper to the mage", "Magier anflüstern", "Chuchoter au mage", "Susurrar al mago", "Sussurrar ao mago", "Sussurra al mago", "Шёпот магу", "마법사에게 귓속말", "密语法师", "密語法師")
add("Group chat", "Gruppenchat", "Chat de groupe", "Chat de grupo", "Chat do grupo", "Chat di gruppo", "Чат группы", "파티 대화", "队伍聊天", "隊伍聊天")
add("Stock check when entering a dungeon or raid", "Vorrat beim Betreten einer Instanz prüfen", "Vérifier le stock en entrant en donjon ou raid", "Revisar existencias al entrar en mazmorra o banda", "Verificar estoque ao entrar em masmorra ou raide", "Controlla scorte entrando in spedizioni o incursioni", "Проверять запас при входе в подземелье или рейд", "던전 및 공격대 입장 시 재고 확인", "进入副本时检查库存", "進入副本時檢查存量")
add("Remind me at vendors", "Beim Händler erinnern", "Rappel chez les marchands", "Avisar en vendedores", "Avisar nos vendedores", "Ricorda dai mercanti", "Напоминать у торговцев", "상인 방문 시 알림", "商人处提醒", "商人處提醒")
add("Warn below N drinks", "Warnen unter N Getränken", "Alerte sous N boissons", "Avisar con menos de N", "Avisar abaixo de N", "Avvisa sotto N bevande", "Предупреждать ниже N", "음료 N개 미만 알림", "少于 N 瓶时提醒", "少於 N 瓶時提醒")
add("Also warn once if I drop below it during the run", "Auch während des Besuchs einmal warnen", "Avertir aussi une fois en cours de route", "Avisar también una vez durante la partida", "Avisar também uma vez durante a incursão", "Avvisa anche una volta durante la sessione", "Также один раз предупредить во время похода", "진행 중 부족하면 한 번 더 알림", "副本中低于阈值时也提醒一次", "副本中低於門檻時也提醒一次")
add("In a dungeon I've run before, go by what it took", "Früheren Verbrauch im Dungeon verwenden", "Utiliser la consommation passée de ce donjon", "Usar consumo anterior de la mazmorra", "Usar consumo anterior da masmorra", "Usa consumo precedente della spedizione", "Учитывать расход в прошлых походах", "이 던전의 이전 사용량 반영", "参考该副本以往用量", "參考該副本以往用量")
add("Check stock now", "Vorrat prüfen", "Vérifier le stock", "Revisar existencias", "Verificar estoque", "Controlla scorte", "Проверить запас", "재고 확인", "检查库存", "檢查存量")
add("Dungeon run tally", "Dungeonstatistik", "Bilan de donjon", "Historial de mazmorras", "Histórico de masmorras", "Registro spedizioni", "Статистика походов", "던전 기록", "副本统计", "副本統計")
add("Keep a tally of each dungeon or raid run", "Jeden Besuch protokollieren", "Enregistrer chaque donjon ou raid", "Registrar cada mazmorra o banda", "Registrar cada masmorra ou raide", "Registra ogni spedizione o incursione", "Записывать каждый поход или рейд", "던전 및 공격대 기록 저장", "记录每次副本", "記錄每次副本")
add("Open summary when I leave", "Beim Verlassen Übersicht öffnen", "Ouvrir le bilan en sortant", "Abrir resumen al salir", "Abrir resumo ao sair", "Apri riepilogo all’uscita", "Открыть итог при выходе", "나갈 때 요약 열기", "离开时打开摘要", "離開時開啟摘要")
add("Print the tally when I leave", "Beim Verlassen im Chat ausgeben", "Afficher le bilan dans le chat en sortant", "Mostrar resumen en el chat al salir", "Mostrar resumo no chat ao sair", "Mostra riepilogo in chat all’uscita", "Вывести итог в чат при выходе", "나갈 때 대화창에 요약 표시", "离开时在聊天栏显示统计", "離開時在聊天欄顯示統計")
add("Show recent runs", "Letzte Besuche", "Dernières sorties", "Últimas partidas", "Últimas incursões", "Ultime sessioni", "Недавние походы", "최근 기록 보기", "查看近期记录", "查看近期紀錄")
add("Ask %s for water", "%s um Wasser bitten", "Demander de l’eau à %s", "Pedir agua a %s", "Pedir água a %s", "Chiedi acqua a %s", "Попросить воды у %s", "%s에게 물 요청", "向%s要水", "向%s要水")
add("In your bags", "Im Inventar", "Dans vos sacs", "En tus bolsas", "Nas bolsas", "Nelle borse", "В сумках", "가방 안", "背包中", "背包內")
add("No drinks in your bags.", "Keine Getränke im Inventar.", "Aucune boisson dans vos sacs.", "No tienes bebidas.", "Sem bebidas nas bolsas.", "Nessuna bevanda nelle borse.", "В сумках нет напитков.", "가방에 음료가 없습니다.", "背包里没有饮料。", "背包裡沒有飲料。")
add("No usable drink to recommend.", "Kein passendes Getränk.", "Aucune boisson utilisable.", "No hay bebidas disponibles.", "Nenhuma bebida disponível.", "Nessuna bevanda disponibile.", "Нет подходящих напитков.", "사용 가능한 음료가 없습니다.", "没有可用饮料。", "沒有可用飲料。")
add("Mana is full, nothing to recommend.", "Mana ist voll, keine Empfehlung.", "Mana plein, rien à conseiller.", "Maná lleno, nada que recomendar.", "Mana cheia, nada a recomendar.", "Mana pieno, niente da consigliare.", "Мана полная, советовать нечего.", "마나가 가득 차 추천할 음료가 없습니다.", "法力已满，无需推荐饮料。", "法力已滿，無需推薦飲料。")
add("mana unknown", "Mana unbekannt", "mana inconnu", "maná desconocido", "mana desconhecida", "mana sconosciuto", "мана неизвестна", "마나 알 수 없음", "法力未知", "法力未知")
add("needed", "benötigt", "nécessaires", "necesarias", "necessárias", "necessarie", "нужно", "필요", "需要", "需要")
add("refills", "Füllungen", "recharges", "recargas", "recargas", "ricariche", "восполнений", "회복 횟수", "回满次数", "回滿次數")
add("Drag me", "Verschieben", "Déplacer", "Arrastrar", "Arraste", "Trascina", "Перетащить", "드래그", "拖动", "拖曳")
add("paused", "pausiert", "en pause", "en pausa", "pausado", "in pausa", "пауза", "일시 정지", "已暂停", "已暫停")
add("outside a dungeon", "außerhalb der Instanz", "hors donjon", "fuera de mazmorra", "fora da masmorra", "fuori spedizione", "вне подземелья", "던전 밖", "副本外", "副本外")
add("chat locked", "Chat gesperrt", "discussion bloquée", "chat bloqueado", "chat bloqueado", "chat bloccata", "чат недоступен", "대화 제한", "聊天受限", "聊天受限")
add("Group messages on", "Gruppenmeldungen an", "Messages de groupe activés", "Mensajes de grupo activos", "Mensagens de grupo ativas", "Messaggi di gruppo attivi", "Сообщения группе включены", "파티 메시지 켜짐", "队伍消息已开启", "隊伍訊息已開啟")
add("Group messages paused", "Gruppenmeldungen pausiert", "Messages de groupe suspendus", "Mensajes de grupo pausados", "Mensagens de grupo pausadas", "Messaggi di gruppo sospesi", "Сообщения группе приостановлены", "파티 메시지 일시 정지", "队伍消息已暂停", "隊伍訊息已暫停")
add("Not in a group", "Keine Gruppe", "Hors groupe", "Sin grupo", "Sem grupo", "Fuori gruppo", "Нет группы", "파티 없음", "未组队", "未組隊")
add("History cleared", "Verlauf gelöscht", "Historique effacé", "Historial borrado", "Histórico apagado", "Cronologia cancellata", "История очищена", "기록 삭제 완료", "历史已清除", "歷史已清除")
add("Run", "Besuch", "Sortie", "Partida", "Incursão", "Sessione", "Поход", "진행", "本次", "本次")
add("Help", "Hilfe", "Aide", "Ayuda", "Ajuda", "Aiuto", "Помощь", "도움말", "帮助", "說明")
add("Always", "Immer", "Toujours", "Siempre", "Sempre", "Sempre", "Всегда", "항상", "始终", "總是")
add("Click to send", "Zum Senden klicken", "Cliquer pour envoyer", "Clic para enviar", "Clique para enviar", "Clic per inviare", "Нажмите для отправки", "클릭하여 보내기", "点击发送", "點擊傳送")
add("Only out of combat", "Nur außerhalb des Kampfes", "Hors combat uniquement", "Solo fuera de combate", "Só fora de combate", "Solo fuori combattimento", "Только вне боя", "비전투 중에만", "仅限脱战时", "僅限脫戰時")
add("Use the highest recent count", "Höchsten Verbrauch verwenden", "Prendre le maximum récent", "Usar el máximo reciente", "Usar o maior consumo recente", "Usa il massimo recente", "Использовать недавний максимум", "최근 최대 사용량 기준", "采用近期最大用量", "採用近期最大用量")
add("Install Snag", "Snag installieren", "Installer Snag", "Instalar Snag", "Instale Snag", "Installa Snag", "Установите Snag", "Snag 설치", "安装 Snag", "安裝 Snag")

for _, tier in ipairs({ "FYI", "Heads-up", "Low" }) do
  strings[tier .. " at or above %"] = L(tier) .. " ≥ %"
end
local order = L("FYI") .. " > " .. L("Heads-up") .. " > " .. L("Low") .. " > " .. L("CRITICAL")
strings["Cutoffs must stay in order: FYI > Heads-up > Low."] = order

-- Short, locale-independent examples keep the localized tooltips within the options panel.
local hints = {
  fyiCut = order, headsCut = order, lowCut = order,
  text = "%m = " .. L("Mana") .. " %", template = "%m = " .. L("Mana") .. " %",
  locked = "/drink unlock · " .. L("Drag me") .. " · /drink lock",
  channel = L("Auto") .. " · " .. L("Instance") .. " → " .. L("Raid") .. " → " .. L("Party"),
  below = "100 = " .. L("Always"), instanceOnly = "/drink pause · /drink resume",
  chatPrefix = "[Drink] " .. L("Drinking"), overrides = "159 = 151, 18",
  useDowntime = L("Between pulls") .. " · 3–5 " .. L("pulls"),
  learn = L("Use the highest recent count") .. " · " .. L("Dungeon run tally"),
  show = "/drink runs · /drink runs clear", stats = L("Drink recommendation") .. " · " .. L("Full") .. " ~18s",
  seconds = L("Only out of combat"), skipInPvP = L("Drink button") .. " · " .. L("Enabled"),
  threshold = L("STOCK UP"), dedupSeconds = L("Message") .. " → … → " .. L("Message"),
  lowOnlyOffResource = L("Low") .. " + " .. L("CRITICAL"),
}
function ns.TranslateOptions(group)
  for key, opt in pairs(group.args) do
    if type(opt.name) == "string" then opt.name = L(opt.name) end
    if opt.desc then
      opt.desc = hints[key] or opt.name
      if key == "enabled" then
        opt.desc = L("Only out of combat")
        if group.name == L("Ask a mage for water") then opt.desc = L("Click to send") end
        if group.name == L("Dungeon run tally") then opt.desc = "5 × " .. L("Run") end
      end
    end
    if type(opt.values) == "table" then
      local translated = {}
      for id, value in pairs(opt.values) do translated[id] = L(value) end
      opt.values = translated
    end
    if opt.type == "toggle" or opt.type == "select" or opt.type == "execute" or opt.type == "range" then
      opt.width = "full"
    end
    if opt.args then ns.TranslateOptions(opt) end
  end
end
