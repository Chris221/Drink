# [Drink](https://www.curseforge.com/wow/addons/drink)

## Changes
### Changes in 1.6.2
- On WoW Forever, the "Ask a mage for water" button now whispers the mage's full name, surname included.
- Typing `/reload` or switching profiles while the game's Edit Mode is open no longer leaves the alert and drink button unlocked. If yours are stuck that way, type `/drink lock` once.
- On clients that aren't in English, Drink keeps checking for a drink's buff until the game answers. Before, one missed answer could mean no Drinking, Ready or progress bar for that drink until `/reload`.

### Changes in 1.6.1
- Drinks you just looted or bought are recognized right away. Before, Drink could miss one until you typed `/reload`, and `/drink stock` said you had no drinks.
- Stock counts and warnings include drinks you can't use this moment, such as one on cooldown.

### Changes in 1.6.0
- Drink now runs on Classic Era and TBC Anniversary, from the same download as Retail, Mists of Pandaria Classic and WoW Forever.
- WoWInterface now offers Drink for WoW Forever too.
- `/drink test drink` at full mana now says your mana is full instead of "No usable drink to recommend."

### Changes in 1.5.0
- Live drinking bar with a Ready marker, estimated times to Ready and full, and an optional chime. Clients with hidden mana get a simplified display.
- Optional quieter reminders, estimated pulls remaining, icon-only alerts, per-tier fonts and sounds, LibSharedMedia support and adjustable flash intensity.
- The drink button shows your keybind, a countdown sweep and the reason for its choice. Its default is now 10 seconds, adjustable from 2 to 30. Pick a favorite by name or item ID.
- New presets, a local preview and a position reset under Alert. Vendor reminders and separate mage-water preferences are under Drinks.
- `/drink runs` opens dated run history with averages and comparisons. Use `/drink runs chat` for the original text view or enable the expanded summary on exit.
- Localized controls and gameplay feedback for German, French, Spanish, Portuguese, Italian, Russian, Korean and both Chinese scripts.
- Expired recommendations clear between fights. Stock messages yield to active alerts and drinking progress.

### Changes in 1.4.0
- Drink now recognizes drinks and conjured water on non-English clients (German, French, Spanish, Portuguese, Italian, Russian, Korean and Chinese), not just English. On those clients, a one-time chat note asks you to report anything it gets wrong
- Marked as up to date for retail 12.2.0

### Changes in 1.3.0
- Drink's Lua errors now go to [Snag](https://github.com/Chris221/Snag), which addon managers install with Drink. When Drink hits a bug, a chat line says so; type `/snag` to copy the report and paste it at chrissiena.com/bugs. `/drink bug` points you there

### Changes in 1.2.0
- New option, **No alerts in battlegrounds or arenas** (off by default, under **Alert**): skips the after-fight mana alert there. The drink button still shows
- Fixed a stream of Lua errors in battlegrounds on WoW Forever, where the game hides your buffs from addons. Drink now just can't tell you're drinking there, so it no longer posts Drinking or Ready mid-match

### Changes in 1.1.0
- `/drink pause` keeps Drinking, Ready and the mana report out of the group you're in; `/drink resume` turns them back on. The pause ends by itself when you leave the group and survives a `/reload`. While paused, each message follows its "Solo: only I see it" box, tagged `(paused)`
- New option, **Only announce in dungeons and raids** (off by default): in the open world, battlegrounds and arenas, group messages are handled as if you were solo

### Changes in 1.0.1
- Messages your group sees (and the whisper asking a mage for water) now start with a customizable prefix, `[Drink]` by default, then a space; leave it empty for none. Messages only you see are unchanged

### Changes in 1.0.0
- First release, for WoW Forever (1.60), Mists of Pandaria Classic (5.5) and Retail/Midnight (12.x) from one folder
- Combat-end alert scaled by mana %: FYI ("Top up?", small and silent), Heads-up ("Drink soon"), Low and CRITICAL ("DRINK!"), each louder than the last, with a red screen-edge flash at Critical
- "Drinking — 34% mana" posted to instance, raid or party chat once per break; never at full mana (buff food) or after a `/reload` mid-drink
- Optional end-of-fight mana report; when solo, both messages print just to you
- "Which drink?" button after a fight: the smallest drink in your bags that refills you, learning the usual time between pulls in the zone; mage water preferred; click it or use the keybind to drink
- Stock check on entering a dungeon or raid, a mid-run "STOCK UP" warning, and an "Ask <mage> for water" button when you're low
- Dungeon run tally: drinks, drinking time and pulls that cut a drink short per run, `/drink runs` to list them, and a stock check that learns from past runs
- Drink stats line (time to full, counting regen), "Ready — 85% mana" when you stand up, and "PULL - stand up!" if the group pulls while you're sitting
- Quiet in bear and cat form (and on Retail specs that don't fight with mana) unless mana is Low or Critical; no mage-water button for mages
- Works with WoW Forever's hidden mana: the alert still shows your real %, and the game decides when you're low
- Edit Mode unlocks the alert and drink button for placing; per-character profiles; every threshold, alert text, sound and message is configurable
