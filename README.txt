====================================================================
  FOREVER CLAUDE OVERLAY (FCO)
  Version 1.9.5   |   Created by JB on December 8, 2026
  Proprietary software. All rights reserved (see LICENSE.txt).
====================================================================

FCO is a chat window that sits on top of World of Warcraft (made for
WoW: Forever). Ask Claude anything while you play: builds, macros,
quests, gear, "what is on my screen?". It answers in the window,
without alt-tabbing out of the game.


--------------------------------------------------------------------
  QUICK SETUP (5 minutes)
--------------------------------------------------------------------

1. START FCO
   Use the "Forever Claude Overlay" shortcut (desktop or Start menu).
   Press SCROLL LOCK to show or hide it. No Scroll Lock key on your
   keyboard? Open Settings (gear icon) > General > Show / hide key.

2. START CLAUDE
   FCO is the window you type in. Claude Code is the part that
   answers. It runs in its own window on your PC.
   - Top right of FCO says "Start Claude"? Click it.
   - The first time, Claude asks if you trust the FCO folder: Yes.
   - Not signed in yet? Follow Claude's sign-in steps once.
   - Keep the Claude window open while you play (minimized is fine).
   When FCO shows a green "Claude listening", you are ready.
   Easier: turn on auto-Claude (the installer asks, or Settings >
   Claude). FCO then starts Claude by itself, hidden, every time FCO
   starts and stops it when FCO closes. No window to keep open.

3. LOAD THE ADDON IN WOW
   The installer put the FCO addon in your WoW AddOns folder.
   In game type:  /reload
   (At the character screen, make sure "FCO" is ticked under AddOns.)

4. ADD YOUR CHARACTER
   In WoW type:  /fco detect   and click Yes.
   Your game UI reloads for a few seconds (that's how WoW lets addons
   save data). FCO picks it up and makes a profile for that character.
   Now Claude knows your gear, talents, stats, spells, action bars,
   macros, bags, reputation, quests and more. It refreshes by itself
   every time you log out or /reload.

5. ASK SOMETHING
   Show FCO, type a question, press Enter. That's it.


--------------------------------------------------------------------
  THE BUTTONS  (hover any icon in FCO to see its name)
--------------------------------------------------------------------

  Paper plane ....... Send your message (or press Enter)
  Camera ............ Take a photo of your screen into the library
  Highlighter ....... Drag a box on your screen. Your next message
                      asks Claude to focus on that spot. FCO keeps
                      only your last highlight (focus.png).
                      When Claude asks for a highlight, tap the word
                      "highlighter" in its answer: draw the box and
                      Claude answers by itself.
  Pin (SHOW ME) ..... Instantly marks what Claude just talked about
                      (Claude saves the spot with its answer, from a
                      quiet screen photo FCO takes as you send). Press
                      again to hide. No saved spot? It asks Claude.
  Picture ........... Photo library: see your last 5 photos
  Camera + plane .... Take a photo AND send it with your message
  Copy sheets ....... Copy the macro from Claude's last answer,
                      then paste it into WoW's macro window. Every
                      macro also sits in its own "Copy window" in the
                      chat, with a Copy button in its corner.
  Clear chat ........ (under the chat, right side) Clears the chat
                      at once, no Claude needed. Undo for 8 seconds.
  Lightning ......... Quick actions:
                      Quick questions (edit them in Settings > Chat)
                      Quick guides (your profile's guide links,
                        one by one or all at once, in your browser)
                      Volume mixes (switch to a saved mix)

  Title bar:  Discord quick join  |  ?  guide  |  person  profiles  |
              gear  settings  |  lock  size (locked / drag the right
              or bottom edge to resize)  |  power  |  X  hide
  Power button: Exit FCO, Exit WoW Forever, Restart or Shut down your
  PC (each asks first). Restart / Shut down need FCO to run as
  administrator: an amber warning icon means it isn't; click it to fix
  (Windows asks once). On / off: Settings > General.


--------------------------------------------------------------------
  PHOTO LIBRARY
--------------------------------------------------------------------

  - FCO keeps your last 5 photos, numbered #1, #2, #3...
    A 6th photo replaces the oldest.
  - The library shows one big photo at a time. Use the arrows,
    the counter shows where you are, like (2/5).
  - Paperclip = attach that photo to your message.
    Expand arrows = see it almost full screen.
    Trash bin = delete it (FCO asks first).
  - You can also type  [P3]  in a message to attach photo #3.
  - Photos are temporary. They are deleted when you exit FCO
    (right-click FCO > Exit). Hiding FCO keeps them.


--------------------------------------------------------------------
  PROFILES  (person icon)
--------------------------------------------------------------------

  One profile per character. Each one holds:
  - Character data from /fco detect (gear, talents, stats...)
  - Links: paste guide pages (talent builds, rotations). Claude
    follows them when they help answer you.
  - Notes: anything Claude should always know ("I play PvP",
    "I'm saving gold for my mount").
  Claude reads your active profile with every message.
  Profiles are named after the character: Teen Titans (full name) or
  Teen (first name only), set in Settings > Profile.
  Switch, update, create, rename or delete profiles from the menu.
  Open all guide links: person menu, Settings > Profile, or one at a
  time from Quick actions > Quick guides. Write a link as just the
  address, or "Name - https://..." to give it a name in the menu.


--------------------------------------------------------------------
  IN-GAME COMMANDS  (FCO addon)
--------------------------------------------------------------------

  /fco detect .......... Send your character (click Yes; UI reloads)
  /fco chat ............ Sort your chat into tabs: General
                         (everything but Trade), Combat Log,
                         Channels (/1 /2 /3), Local, Party,
                         Whispers, Loot (only your own loot,
                         crafting, money, skills, XP). Asks first.
  /fco help ............ List the commands
  (/claude works the same as /fco)

  How the addon talks to FCO: only through things you do yourself.
  /fco detect saves your character when the UI reloads; FCO reads
  that saved file. You ask Claude in the FCO window. FCO never
  types or clicks in WoW, so it stays within the game's rules.


--------------------------------------------------------------------
  SETTINGS  (gear icon)
--------------------------------------------------------------------

  General ..... Show / hide key, open behavior, only show over WoW
  Look ........ Theme (Horde, Alliance, Neutral, Arcane, Custom),
                size, panel width, photo library size, opacity
  Text ........ "Universal Terminal Content Window Mode" (ON by
                default): easy-to-read text whatever theme you
                pick. Choose any font on your PC, size and colors.
  Theme ....... CUSTOMIZE CURRENT THEME makes an editable copy of
                your theme: change every color and the title font.
  Capture ..... Whole screen or WoW window only, hide FCO in photos,
                the quiet screen photo (only when a message is about
                the screen, so Claude reads fewer pictures)
  Chat ........ Timestamps, history length, quick questions,
                commands without brackets (type P3 or V1 instead of
                [P3] or [V1]; a mix name works as a whole message)
  Profile ..... Links and notes of your active profile
  Volume ...... Up to 5 volume mixes (see VOLUME MIXES below)
  Claude ...... Auto-Claude: start Claude in the background with
                FCO. SET UP CLAUDE installs Claude Code and logs
                you in if needed. START NOW / STOP. FCO helper on/off,
                cheaper Claude model for simple questions on/off.
  Discord ..... Your 2 quick-join channels (see GOOD TO KNOW)


--------------------------------------------------------------------
  VOLUME MIXES  (Settings > Volume)
--------------------------------------------------------------------

  Save how the Windows volume mixer is set right now (main volume and
  every app, like WoW, Discord, Spotify) into one of 5 slots, and name
  it, e.g. Game Mix or Discord Call. To switch:
  - type  [V1]  or  [Game Mix]  in FCO's message box and press Enter
  - or Quick actions > Volume mixes, or USE in Settings > Volume
  FCO does this itself: it costs no Claude usage. Apps that aren't
  open are skipped. Hover a mix name in Settings to see its levels.

  Auto-switch for voice calls (OFF by default): FCO switches to one
  mix when a call starts and another when it ends. A call = Discord,
  Teams, Zoom, Skype, TeamSpeak, Mumble or Slack is using your mic.


--------------------------------------------------------------------
  FCO HELPER  (answers without using Claude)
--------------------------------------------------------------------

  FCO answers simple things itself, instantly and for free. Its
  answers show under the name FCO. Type  what can you do  to see all.
  - Controls: settings, photos, copy, clear chat, clear marks,
    join discord, a volume mix name, switch to <profile>
  - Your character: my level, my gold, my rep with Orgrimmar,
    my quests, my guides
  - Macros: every macro Claude writes is saved. Ask  my charge macro
    or  my macros  to get them back in a Copy window
  - Repeat questions: the same question within 24 hours shows Claude's
    earlier answer (never for follow-ups like "and for prot?")
  - Lookups: where is Deadmire, what drops Ravager (Wowhead link +
    your game notes)
  - Math: 40 ap or 15 str, 12*4+3
  Not sure? It shows what it has plus "Ask Claude anyway". Start a
  message with  !  to always ask Claude. Type  usage  to see how much
  FCO answered vs Claude. Turn it off: Settings > Claude.


--------------------------------------------------------------------
  GOOD TO KNOW
--------------------------------------------------------------------

  - Requirements: Windows 10 or 11, AutoHotkey v2 (the installer
    gets it for you), Claude Code with a Claude Pro or Max plan
    (or an API key), and WoW: Forever for the addon.
  - Screen marks: when Claude answers about a photo it can draw a green
    box over your screen around what it means (an item, a button).
    It's only a picture on top: nothing is sent to WoW.
  - Cost: each message Claude answers uses your normal Claude usage.
    Messages the FCO helper answers cost nothing, and while it waits
    for you, Claude uses nothing.
  - Privacy: everything stays on your PC. Photos and messages only
    go to Claude when you send them.
  - Waiting too long? Click "Claude is thinking" (top right) to
    cancel. Auto-Claude stops right away; a Claude window can't be
    stopped from FCO, so its late answer may still show up.
  - Out of Claude usage? FCO greys out and counts down to when
    Claude is back. Your chat and photos are kept.
  - Install folder (default): %LOCALAPPDATA%\Programs\FCO
    Your profiles, settings and chat history live there.
  - Discord button (title bar): jumps to one of 2 saved channels.
    Set them in Settings > Discord (paste a channel link or a server
    invite). Discord starts first if it isn't open. A new server asks
    you to click Join once, and voice needs Join Voice (Discord rules).
  - FCO is restricted software: it can't be changed through FCO or
    Claude, and modifying its files isn't allowed (LICENSE.txt).
  - Mac / Linux: not supported yet (FCO needs AutoHotkey, which is
    Windows only). The addon itself works on any system.


--------------------------------------------------------------------
  TROUBLESHOOTING
--------------------------------------------------------------------

  FCO doesn't show up ....... Press Scroll Lock (or your chosen
                              key). Or right-click the tray icon.
  "Start Claude" does nothing  Claude Code isn't installed. Get it
                              at https://claude.com/claude-code
  /fco does nothing in WoW .. /reload, and check the FCO addon is
                              ticked at the character screen.
  Character didn't arrive ... Make sure FCO is running, then /fco
                              detect again and click Yes.
  Wrong character in profile  Person icon > Auto-detect & update.


--------------------------------------------------------------------
  UPDATES
--------------------------------------------------------------------

  When FCO starts it checks for a newer version (free, from GitHub)
  and asks before updating. Your settings, profiles and chat are kept.
  Check by hand: right-click FCO > Check for updates.
  Turn it off: Settings > General. What changed: CHANGES.txt.
  Version numbers count like an odometer: every update adds 1 to the
  last digit, and after 9 the next digit goes up (1.9.9 -> 2.0.0).


--------------------------------------------------------------------
  UNINSTALL
--------------------------------------------------------------------

  Don't like it? Removing it takes one click. Open the uninstaller any
  of these ways:
    - right-click FCO > Uninstall FCO
    - Windows Settings > Apps > Forever Claude Overlay > Uninstall
    - Start menu > Forever Claude Overlay > Uninstall FCO
    - double-click Uninstall.cmd in the FCO folder
  It removes the program, its shortcuts, the WoW addon (and the
  addon's saved data), the Apps entry and the temporary photos.
  Tick "Keep my chat, profiles and settings" to keep those for a
  reinstall. Only files FCO made are deleted. AutoHotkey stays: remove
  it in Settings > Apps if nothing else uses it.


====================================================================
  Forever Claude Overlay, created by JB on December 8, 2026.
  Not made by or affiliated with Blizzard Entertainment or Anthropic.
====================================================================