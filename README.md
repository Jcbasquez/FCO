<p align="center"><img src="banner.png" alt="Forever Claude Overlay (FCO): your companion for WoW: Forever, right over the game"></p>

<p align="center"><b>Your WoW: Forever companion that answers most things by itself, and asks Claude only when it really needs to.</b></p>

<h2 align="center"><a href="https://github.com/Jcbasquez/FCO/releases/latest/download/FCO.zip">⬇ Download FCO</a></h2>
<p align="center">Windows 10 and 11 · installs in about a minute · removes cleanly</p>

## Why FCO

Playing WoW: Forever with an AI next to you usually means alt-tabbing, retyping what's on your screen, and spending usage on questions a database could answer. FCO fixes all three:

- **It lives over the game.** A chat panel on top of WoW (Scroll Lock shows / hides it). Keep playing while you ask.
- **FCO answers first, for free.** FCO carries its own copy of WoW: Forever's data, read from the game client's own tables: items with their real stats, drops, vendors, quests, NPCs, spells, recipes, talents and auction house prices. Most questions are answered **instantly and without using any Claude usage**:
  - "Where is Deadmire?", "Who drops Ravager?", "What does Bloodthirst do?"
  - "Best helm for me", "Is this an upgrade?", "What enchants fit my boots?"
  - "What do I need for Tasty Lion Steak?", "What should I cook at 201?", "Which alchemy recipe makes the most gold?"
  - "What spells do I get at 40?", "What do I learn next?"
  - **Macros:** "make a macro for charge out of combat, shift for sunder armor, otherwise revenge" → FCO writes it from the game's exact spell names.
  - Your character's level, gold, reputation, quests, and every macro you've saved.
- **Claude only when it's worth it.** Anything FCO can't answer goes to Claude, with the facts FCO already knows attached, so Claude doesn't have to search for them. Answers from FCO are labeled **FCO**; answers from Claude are labeled **Claude**. Start a message with `!` to always ask Claude.
- **It sees what you see.** Point at part of your screen, or record a few seconds of gameplay, and ask about it. Claude can draw a glowing box on your screen to show you the right button, item or talent.
- **Do more at once.** A mini browser (Wowhead, guides, YouTube) that floats over the game, music, volume mixes, timers, notes, Discord voice controls and widgets: all without leaving WoW.
- **A game for the boring parts.** Follow Defense (`/fd`) is a tower defense inside WoW for flights and long follows: 9 towers to build, 24 to evolve into, talent trees for every class.
- **Your PC, handled.** The `/c` window is your own Claude for Windows tasks (install, clean up, fix things), with an Allow / Deny card before anything runs.

The result: you play, FCO handles the lookups, and your Claude usage goes to the questions that actually need thinking.

## Install

1. Unzip the whole download.
2. Double-click `Install.cmd`. **Quick install** uses the recommended choices and shows them before it changes anything. **Customize** lets you pick everything yourself, and import your data if you're moving PCs.
3. Get the WoW addon from **[CurseForge](https://www.curseforge.com/wow/addons/fco)**. Setup has a button for it and shows when it's in.
4. In WoW, type `/fco detect` and click Yes.

<p align="center"><img src="setup.png" width="720" alt="FCO setup: the welcome page with Quick install and Customize"></p>

You need Windows 10 or 11. FCO's own answers work without Claude; for Claude's answers you need a Claude Pro or Max plan. Setup installs AutoHotkey v2 if it's missing, and can install Claude Code. Prefer letting Claude do it? Run `Install with Claude.cmd` instead (uses some Claude usage).

FCO checks for updates when it starts and asks first. The WoW addon isn't part of this download: it is only available on CurseForge, and its updates come from there.

## Uninstall

Windows Settings > Apps > Forever Claude Overlay (FCO) > Uninstall. One question: save your data in a file, leave it for later, or delete it too.

<p align="center"><img src="uninstall.png" width="480" alt="FCO uninstaller: save, leave or delete your data"></p>

FCO never types or clicks into the game: everything in WoW is done by you.

FCO is proprietary software, see [LICENSE.txt](LICENSE.txt). Created by JB. Game data from the WoW: Forever client tables and [ForeverDB](https://github.com/foreverfraddons/forever-db) (GPL-3.0). Not made by or affiliated with Blizzard Entertainment or Anthropic.
