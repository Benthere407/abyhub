# abyhub

An Abyssea and Empyrean toolkit for Ashita v4, made for the CatsEyeXI private server (level 75).

## What it does

- **Key items:** pop key items for every Abyssea NM, what you own, and an on-screen pinned panel.
- **Staggers:** RED (elemental weapon skills), BLUE (physical weapon skills for the current window) and YELLOW (spells by day) lists, matching the server's own lists.
  - Pop any colour out to its own on-screen panel, with check boxes, sort, a job filter for yellow spells, and a STAGGERED tag with the 30s Terror countdown when your target is staggered.
  - Big on-screen alerts when a stagger lands.
- **Atma:** every atma, where it drops and what it does.
- **Empyrean:** armour, NMs and weapons progress.
- **Lights:** an on-screen lights bar (one line or stacked), plus coloured light circles above mob names.
- **NM tree:** the full path to each final NM: key items, the NMs that drop them, and what pops those.
- **Mob watch:** whether your target is casting or readying a TP move, with a countdown bar and what it did recently.
- **Ground marker** (off by default): a marker under each mob.

## Install

1. Download `abyhub.zip` from the [latest release](../../releases/latest).
2. Unzip it into `Ashita/addons/` so you have `Ashita/addons/abyhub/abyhub.lua`.
3. In game: `/addon load abyhub` (or add that line to your `boot.txt`).

The old `abylights` and `mobwatch` addons are now part of abyhub, so unload them if you still have them.

## Commands

```
/aby                         show / hide the window
/aby ki | stagger | atma | empyrean | lights | tree | watch    open a tab
/aby watch on | off | toggle mob watch pop-out
/aby alerts [target|any|off] stagger popups
/aby test [red|yellow|blue|white]   test a stagger popup
/aby reset                   re-centre the window
/abylights                   lights bar on / off
/abylights stack             lights bar: stacked / one line
```

Type `/aby help` in game for the full list.

## Changes

See [CHANGELOG.md](CHANGELOG.md).
