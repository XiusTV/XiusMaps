# Xius Maps (`XiusMaps`)

**Xius Maps** is the unified World Map, Flight Map, and Dungeon/Raid map suite for **World of Warcraft: Forever**, built on **Xius Core**. One addon covers seamless open-world navigation, satellite terrain, place search, custom waypoints, and full interior instance maps with boss pins, routes, and loot.

**Requires:** [Xius Core](https://www.curseforge.com/wow/addons/xius-core)  
**Interface:** `16001` (WoW Forever)  
**Commands:** `/xmap` · `/xinst`  
**Version:** `1.0.0`

---

## Key Features

### World Map Zoom & Pan
Seamless zoom and pan across stitched continents and zones. Scroll the mouse wheel to zoom at the cursor, drag to pan, left-click to zoom into a place, and right-click to zoom out a level — without breaking the quest log or other map icons.

### Satellite View & Fog Reveal
Toggle **Satellite View** for true-colour terrain across the World Map and Flight Map. Optionally hide or reveal undiscovered fog so you can explore freely or keep exploration rewards intact.

### Find a Place Search
Live **Find a Place** search for zones, towns, dungeons, flight points, NPCs, and more. Select a result to jump the map there instantly (bindable key).

### Custom Waypoints
Drop and follow custom map pins. Set a waypoint from the map and keep Blizzard’s arrow (and TomTom’s, when installed) in sync.

### Movement Fade
Optionally fade the map while you move so it stays out of the way during travel, then returns when you stop.

### Unified Dungeon & Raid Interior Maps
Open any dungeon or raid interior map from the World Map, Flight Map, entrance pins, the Zone/Instance dropdown, or `/xinst`. Color-coded boss pins show **Required**, **Optional**, and **Completed** encounters at a glance.

### Bosses / Route / Loot Tabs
A docked drawer on the instance map with three tabs:
- **Bosses** — encounter list with pin status
- **Route** — recommended path checklist with live progress
- **Loot** — boss loot tables (AtlasLoot when available, built-in lists otherwise)

### Automatic Route Tracking
Default routes advance automatically as bosses die or you reach the next stop, so the checklist and path stay in sync during the run.

### Custom Route Builder, Export & Import
Build your own routes on the Route tab, switch between Default and Custom, then export or import route data to share with friends or alts.

### Continent-Overview Flight Map
A zoomable continent Flight Map replaces the default taxi frame: pan and zoom the full overview, preview curved flight paths and timers, and see quest markers plus dungeon/raid entrances while choosing a destination.

---

## Controls & Slash Commands

| Action | Input |
| :--- | :--- |
| Open Xius Maps settings (Xius Core) | `/xmap` or `/xmaps` |
| Toggle / open instance map | `/xinst` (aliases: `/xi`) |
| Toggle Satellite View | `/xmap satellite` or `/xmap sat` |
| Toggle fog reveal | `/xmap fog` or `/xmap explore` |
| Open Flight Map settings | `/xmap flight` |
| Reset World Map & Flight Map positions | `/xmap reset` |
| Reset instance route progress | `/xinst reset` |
| Instance route help | `/xinst help` |
| Find a Place (keybind) | Options → Key Bindings → Xius Maps |
| Open map inside an instance | `M` (Shift+M for exterior World Map) |

All settings live under **Xius Core → Maps**.

---

## More Addons by Xius

- **[Xius Core](https://www.curseforge.com/wow/addons/xius-core)** — Central settings hub, profiles, Quality of Life toolkit, and account gold tracker
- **[Xius Debug](https://github.com/XiusTV/XiusDebug)** (`/xbug`) — Lua error, secret-value, and combat-taint capture viewer
- **[Xius Gear Set](https://github.com/XiusTV/XiusGearSet)** (`/xgear`) — Equipment sets, slot flyouts, mount/zone automation, and trinket queue
- **[Xius It's Dead](https://github.com/XiusTV/XiusItsDead)** (`/xdead`) — DoT lethal-threshold prediction on unit frames and nameplates
- **[Xius Kill Streak](https://github.com/XiusTV/XiusKillStreak)** (`/xkill`) — Ten-tier escalating PvE/PvP kill streak announcer
- **[Xius Layer Swap](https://github.com/XiusTV/XiusLayer)** (`/xlayer`) — Open-world layer detection, hop requests, and automated hosting
- **[Xius Marks Bar](https://github.com/XiusTV/XiusMarksBar)** (`/xmark`) — Compact raid marking bar, radial wheels, and pull timers
- **[Xius Max Graphics](https://github.com/XiusTV/XiusMaxGFX)** (`/xgfx`) — Graphics presets, screen tints, and gather/loot sparkles
- **[Xius Spell Upgrade](https://github.com/XiusTV/XiusSpellUpgrade)** (`/xspell`) — Action-bar spell rank scanner and one-click upgrades
- **[Xius Threat Meter](https://github.com/XiusTV/XiusThreatMeter)** (`/xthreat`) — Live group threat meter and out-of-combat ability estimator
- **[Xius XP/Rep Tracker](https://github.com/XiusTV/XiusXPRepTracker)** (`/xxp`) — Movable XP, reputation, battleground record, and session telemetry HUD

---

## Author & Links

- **Author:** Xius
- **Twitch:** [https://www.twitch.tv/xiustv](https://www.twitch.tv/xiustv)
- **GitHub:** [https://github.com/XiusTV/XiusMaps](https://github.com/XiusTV/XiusMaps)

---

## Development & AI Disclosure

Developed and maintained by **Xius** using AI-assisted development tools (Cursor / Grok Build and Google Antigravity) for Lua structuring, map data organization, and feature iteration. World Map zoom/pan, Satellite View, instance routes, boss pins, Flight Map behavior, and slash commands were directed, tested, and verified in-game by the author.
