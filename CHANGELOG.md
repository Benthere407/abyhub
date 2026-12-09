# abyhub changelog

## 3.3.0 (2026-12-05)

Everything below was added on top of 3.2.0. It's all on the stagger pop-outs and the STAGGERS tab, plus one mob watch fix.

### Stagger pop-outs

- **STAGGERED tag on the pop-outs:** when your target (or the last mob you targeted) is staggered, that colour's pop-out (RED, BLUE or YELLOW) shows **STAGGERED** in its header. It counts down the 30s of Terror, then stays lit for that mob. It works even with stagger popups off, and is cleared when you zone. `/aby test red | blue | yellow` marks your current target so you can see it.
- **Check-off list on each panel:** every row has a check box. Tick off what you've already tried on the NM; it greys out and is struck through. Clicking the name works too. A **Clear all** button at the top resets that colour for the next NM. Check marks last until you reload.
- **Sort on each panel:** a SORT row under the header orders the list. RED can sort by List, Weapon or Element, BLUE by List or Weapon, and YELLOW by List or Element. The choice is saved.
- **Lined-up columns:** the weapon and element columns on the panels are now left-aligned in fixed columns instead of following each name.
- **YELLOW pop-out shows three days:** yesterday's, today's and tomorrow's spells, in that order, tagged YESTERDAY / TODAY / TOMORROW, with each spell's element. "Only what works now" keeps all three days on the yellow pop-out.
- **Job dropdown on the YELLOW pop-out:** pick All jobs, My job (your main job) or a job, and only the spells that job can cast stay listed. For example, NIN leaves just the ninjutsu, BLM just the black magic, BLU just the blue magic. It filters every yellow row, single ticks included. The choice is saved. Job lists follow retail (bg-wiki): tier III elemental is BLM / SCH / GEO / RDM / DRK, tier IV is BLM / SCH / GEO / RDM, -ga III and ancient magic are BLM only, Drain and Aspir are BLM / DRK / SCH / GEO, Bio II is BLM / RDM / DRK.

### STAGGERS tab

- **YELLOW card on the tab lists all 8 days**, with PREV / TODAY / NEXT tagged. "Show all" now only affects blue.

### Stagger data

- **Stagger lists match CatsEyeXI:** checked against the server's own lists (LandSandBoat `abyssea.lua`, which the CatsEyeXI Edition Abyssea addon matches).
  - Yellow, Lightsday: "Banishga III" (not castable at 75) replaced with **Banishga** and **Banishga II**.
  - Blue, Piercing: added the marksmanship weapon skills **Slug Shot, Blast Shot, Heavy Shot, Detonator**.
  - Blue, Blunt: added the staff weapon skills **Heavy Swing, Shell Crusher, Full Swing, Spirit Taker, Retribution**.
  - Red was already correct.

### Fixes

- `abymobwatch.lua:334: attempt to call field 'num_stepper'`: the number stepper lived inside a scoped block, so the MOB WATCH tab was handed nil. It's now passed through properly.
- The zip no longer includes `abyhub_empyrean.lua` (your saved Empyrean tab settings).

### Files

| File | Status |
|---|---|
| `abystagpins.lua` | changed: check-off list, sort, columns, yellow three days, job dropdown, STAGGERED tag |
| `abyhub.lua` | changed: version 3.3.0, stagger data, per-mob stagger memory, yellow card shows all days, saves sort and job |

## 3.2.0 (2026-12-05)

Everything below was added on top of 3.1.0.

### New tabs

- **LIGHTS tab (5):** settings for the on-screen lights bar, with a live preview. `/aby lights` opens it.
- **MOB LIGHTS tab (6):** every mob lights option now lives here, styled like the rest of abyhub. The separate Vanacore-style settings window is gone. `/aby ml` opens this tab.
- **NM TREE tab (7):** shows the path to each final NM:
  - Final NM, then its pop key items, then the NMs that drop them, then what pops those NMs (their own key items, or a trade item and the mob that drops it).
  - Sub-NMs are nested under the NM they feed. Timed, lottery and fished NMs are labelled.
  - Pick an expansion and a zone; the zone follows where you are. A "Hide what I already have" chip hides key items you already own. Each final NM shows READY or how many key items you still need, and can be pinned from here.
  - `/aby tree` opens it.
- **MOB WATCH tab (8):** the old mobwatch addon, now part of abyhub. See Mob watch below. `/aby watch` opens it.
- On a narrow window the tab row wraps onto two lines.

### Staggers

- **Pop out a whole colour:** a box on the RED, BLUE and YELLOW card headers puts that colour in its own on-screen panel:
  - RED shows every elemental weapon skill.
  - BLUE shows the weapon skills for the current blue window, and changes with the clock.
  - YELLOW shows today's spells, and changes with the day.
- **Pop out single items:** a box next to each weapon skill and spell adds just that one to its colour's panel. It stays there whatever the window or day, and shows NOW or TODAY when it works.
- RED, BLUE and YELLOW are three separate windows, each dragged on its own. Right-click any of them to open the STAGGERS tab.
- An ON SCREEN row on the tab holds the options: only in Abyssea, only what works now, clear all, and size.

### Mob watch (merged in from the mobwatch addon)

- Shows whether your target is **casting** a spell or **readying** a TP move, with a bar counting down to when it goes off and the time left.
  - Spells use their real cast time.
  - TP moves use a time you set, 2.5s by default, because the server sends no timer for them.
- The pop-out is drawn in abyhub's style:
  - A status dot and the target's name.
  - An IDLE, CASTING or READYING tag.
  - A RECENT list of the last 6 things it did, with interrupted ones marked.
- **Turn the pop-out on or off** with "Show the pop-out" on the tab, or with `/aby watch on|off|toggle`. The tab's button shows ON while it's running.
- **Options:**
  - Only in Abyssea.
  - Only while the target is casting or readying.
  - Show what it did last.
  - Size.
  - TP move time.
- Drag the pop-out to move it. Right-click it to open the MOB WATCH tab. The tab also shows a live copy of the card for your current target.
- Packets are checked by action category first, so other combat messages are skipped straight away. Stuck casts and old history are cleared every 5 seconds.
- The standalone mobwatch line was removed from boot.txt. Its folder is still there.

### Mob lights (merged in from the old abylights addon)

- Shows the lights each mob can give, as coloured circles above its name, using CatsEyeXI's light rules:
  - Pearlescent: pink circle. 5 from normal mobs (a chance), 10 from NMs.
  - Azure: blue circle, for a spell kill.
  - Ruby: red circle, for a physical weapon skill kill.
  - Amber: orange circle, for a magical weapon skill kill.
  - Ebon: shown as "Eb+" on NMs.
  - The number sits inside each circle. The old second line (kill method / "PE5") was removed.
- Light totals come from abyhub, so lights you've capped can be greyed out.
- The label background uses abyhub's grey panel colour and accent border.
- **Options:**
  - On or off.
  - All mobs, or your target only.
  - Range.
  - Circle size.
  - Move the labels left, right, up or down.
- **WHAT TO SHOW** (default in brackets):
  - Pearlescent (on).
  - Ebon (on).
  - Lights a mob gives 0 of (on).
  - Grey out capped lights (off).
- **HOW EACH LIGHT DROPS:** a reference panel. It and WHAT TO SHOW sit directly under the MOB LIGHTS section.
- Mob data covers Abyssea - La Theine, Konschtat and Tahrongi (`abymoblightsdata.lua`).
- The standalone abylights addon and its boot.txt line were removed.

### Ground marker (new, off by default)

- A marker on the ground under each mob, modelled on the Beacon addon, drawn in the game world through VanaCore. If VanaCore isn't available, it falls back to an ImGui drawing.
- It has its own GROUND MARKER section with a live preview:
  - **Size** and **range** (how far away mobs get one).
  - **Shapes:** circle, square, diamond, triangle, hexagon, star.
  - **Designs:** solid, dashed, double, halo, ripple, sigil, compass, bloom, embers, orbit.
  - **Colours:** separate colours for normal mobs, NMs, fill and accent. Fill on or off, with fill strength.
  - **Border:** on or off, with thickness.
  - A bolder marker on your target, animation speed, and whether it shows through walls.
- If the marker hits an error it turns itself off and reports it, instead of unloading abyhub.

### Key items

- A checkbox by each boss on the KEY ITEMS tab pins its NM key items to an on-screen panel.
- **Pinned panel options:**
  - Compact rows.
  - Hide key items you already own.
  - Show which NM drops each one.
  - Only show it inside Abyssea.
  - Its own size.
- Key items are saved per character (`ki_<name>.lua`), so they show right away without zoning. "POP KEY ITEMS" turns orange, with a tooltip, when the data isn't live yet.
- The zone cards stack vertically when the window is made narrow, instead of being forced side by side.

### Lights bar

- New **stacked** layout, one light per row. In this layout:
  - The TIME row uses the same style as the lights, with a bar that drains and turns amber or red when time is low.
  - There is no "LIGHTS" header.
  - The sync status moves into a tooltip.
- You can hide lights you don't track.
- Commands: `/abylights stack` and `/abylights hide|show <light>`.
- Light totals are saved per character (`lights_<name>.lua`).

### Window and controls

- Right-click the lights bar or the pinned key items panel to open the matching abyhub tab.
- Scale steppers, like the other Vanacore menus, for the main menu, the lights bar and the pinned panel. Range is 75–150%.
- Every number stepper also accepts a typed value: click the number, type, press Enter.
- The main window can be resized sideways as well as up and down. Each tab has its own minimum width.

### Performance

- **Mob labels:**
  - Do no work at all, including the camera reads, when both labels and markers are off or you're outside Abyssea.
  - Each mob's light text is built once per name and reused.
  - The list of visible mobs refreshes 5 times a second, while label positions still update every frame.
- **Ground marker:** orbit-style shape lengths are cached instead of rebuilt per mob each frame.
- **Combat messages (stagger tracking):**
  - Skipped outside Abyssea.
  - The message type and target count are checked before the whole packet is unpacked.
- **Saving light totals:** at most once every 2 seconds, plus once on unload, instead of on every light gained.
- **Pinned key items panel:** rows, labels and widths are rebuilt only when your pins, key items or options change. Ownership is checked at most twice a second.
- **Lights bar:**
  - Layout, values, colours and text widths are rebuilt only when something changes.
  - The timer text updates once a second.
  - The "synced … ago" tooltip text is built only while you hover.
  - The on-screen bar and the LIGHTS tab preview keep separate caches.

### Fixes

- "main function has more than 200 local variables": new code was moved into its own modules, scoped blocks and state fields.
- `_tint: not a property of an image`: VanaCore image objects don't accept custom fields, so the ground marker now keeps its tint values in a separate table.
- GROUND MARKER layout: design descriptions no longer show as badges inside the buttons, and rows wrap instead of running under the preview.

### Files

| File | Status |
|---|---|
| `abymoblights.lua` | new: mob lights overlay and its settings |
| `abymoblightsdata.lua` | new: per-zone mob light data, NM lists, caps |
| `abymarker.lua` | new: ground marker shapes and designs (VanaCore and ImGui) |
| `images/dot.png` | new: copied from Beacon, used by the ground marker |
| `abynmtree.lua` | new: NM TREE tab |
| `abynmpops.lua` | new: how each NM spawns (La Theine, Konschtat, Tahrongi) |
| `abymobwatch.lua` | new: MOB WATCH tab and pop-out (was the mobwatch addon) |
| `abymobwatch_settings.lua` | new: saved mob watch settings |
| `abystagpins.lua` | new: on-screen RED / BLUE / YELLOW stagger panels and the STAGGERS tab check boxes |
| `abymoblights_settings.lua` | new: saved mob lights and marker settings |
| `ki_<name>.lua`, `lights_<name>.lua` | new: saved key items and light totals per character |
| `abyhub.lua` | changed: tabs, pins, stagger check boxes, lights bar, scaling, typed steppers, resizing, caching |
| `abytheme.lua` | changed: `push_font` takes a scale |
| `vcmenu.lua` | added during the port, then removed (no longer used) |
| `boot.txt` | changed: abylights and mobwatch lines removed |
