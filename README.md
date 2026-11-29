# dig-macro

External macro for the Roblox experience **DIG**, written in **AutoHotkey v2**.
It reads Roblox's memory to see the real state of the game instead of looking
at pixels on screen.

Based on [OpenMacro XTernal](https://github.com/termx3/OpenMacro-XTernal), a
memory macro for Fisch, which the memory reader comes from. See
[Licence](#licence).

## What it does

- **Digs by itself.** It predicts when the bar crosses the Sweet Spot and clicks
  at that moment; if Endurance runs too low, it settles for the Normal Spot.
- **Does not dig on holes.** Each hole blocks its spot for 120 seconds. Without
  an area, the macro turns in place to the next free spot. It turns towards
  the next spot while the current dig is still going.
- **Works an area.** With an area marked, it walks (Shift Lock, arrow keys and
  W/S) to the nearest free spot inside it, without waiting for holes to clear.
- **Sells the inventory** (Auto Sell, in Settings) when it reaches the amount
  you choose.
- **Uses a horn** (Auto Horn, in Settings) from the hotbar between digs whenever its weather
  (Rainy, Stormy) or event (Blue Moon, Meteor Shower) is not active. The horn
  and your shovel must be in the hotbar. The event horns only work at night, so
  by day a Horizon Horn from the hotbar skips to the night first. Clear, Foggy
  and Cloudy have no horn: Horizon Horns are used until that weather comes up.
  A **Combo** (under Auto Horn) adds a second horn of the other kind, used once
  the first goal is active: a weather during Blue Moon or Meteor Shower, or an
  event during Rainy or Stormy.
- **Places totems** (Auto Totem, in Settings): up to three different totems
  from the hotbar, at the centre of the area (or where you stand, without an
  area). When one runs out, it walks back and places it again.
- **Swaps gear** (Gear swap, in Settings): while a chosen weather or event is active
  it opens the Equipment Bag from the hotbar, equips the chosen shovel and
  charm loadout, and puts the previous shovel and loadout back when it ends.
  The inventory (G) is closed first, since the bag does not work while it is
  open.
- **Reconnects** when Roblox shows Disconnected: after a minute it presses
  Reconnect, which returns to the same server, takes the shovel out of the
  hotbar again and carries on. If the game kicks you instead, it stops.
- **Reports to Discord** (in Settings) through a channel's webhook: a status
  message that updates every minute while digging (counters, last dig and
  money gained in the last hour), a report on a chosen interval, each Secret
  dug, reconnects and stops with a problem. **Send status** posts the status
  at once.
- **Chisels a Charm** (Charm Chisel) until the stats you choose reach the rank
  you ask for, within a spending limit.
- **Overlay** on the game: holes, the area, dig spots and the next target. Its
  readings (holes nearby, area size) show in the window.
- **Showcase mode** for recording videos: covers your name, title and badges
  over your character, your name in the Equipment Bag, Journal and Bank, the
  server region and the game version in black. It is
  turned on under Misc in Settings and stays saved.
- **Fast finish** (off by default, in Settings): at 11% depth or less it
  stops aiming and clicks as fast as possible, wherever the bar is or only
  while the bar is inside the Hit zone.
- **Rarity choice** (in Settings): tick Prismatic, Divine, Secret or
  Primordial and every other dig is cancelled before the first click, by taking
  the shovel out again, so only those are dug. The window counts them as
  Skipped. **Skip just while** limits this to digs that start while a chosen
  weather or event is active; the rest are dug whatever their rarity.
- Stops with a message if Roblox closes, if it cannot read the game, if it leaves
  the area or if something fails several times in a row, and never leaves keys
  held down.

## Requirements

- Windows and [AutoHotkey v2](https://www.autohotkey.com/) (64-bit).
- Roblox installed from roblox.com (the Microsoft Store version cannot be read).
- **Shift Lock Switch** enabled in the Roblox settings.
- An internet connection when Roblox updates, to download the offsets for the
  new version from [Theo's Offsets](https://offsets.imtheo.lol). The macro
  checks them against the game, repairs the ones that come wrong and saves the
  result in `settings/offsets.json`, which it uses until Roblox changes version.

## Usage

1. Open DIG and equip your shovel.
2. Run `DigMacro.ahk`. A small window appears, always on top of the game.
3. Optional: with **Mark**, drag over a clear patch of ground (about 15 × 15
   studs is enough) and stand inside it.
4. Press **Start**.

The window shows the state, the session counters, the weather and event, how
long the run has lasted, the area and a line listing what is switched on. Every
option is set in **Settings** (the gear button), by tab: **Dig** (Fast finish,
rarities), **Events** (Auto Horn and its Combo, Gear swap), **Items** (Auto
Sell, Auto Totem), **Discord**, **Misc** (Showcase, Calibration, Zip logs) and
**Info**.

The game ignores clicks for a moment after the minigame opens, and some totems
or shovels make that moment longer. The macro learns it during the run from the
first clicks that go unregistered; **Adapting** shows at the bottom right of the
window while it does.
The window's title shows the version. At start the macro checks the
[releases page](https://github.com/Larinkos/dig-macro-public/releases); when a
newer version is out, an **Update** button shows while the macro is stopped. It
downloads that version, checks it, installs it over the macro's files (keeping
`settings/` and `logs/`) and restarts; if the new version does not start, the
previous one is put back. The previous version's files stay in `update/` until
the next update. Info in Settings also links to the release, to download it by
hand.
With Shift Lock on the cursor is locked to Roblox, so while the macro works it
is stopped with **F1**.

| Key | Action |
|---|---|
| F1 | Start or stop |
| F2 | Calibration mode: tries several click leads and writes them to the log |
| F3 | Show or hide the overlay |
| F4 | Mark the area by dragging over the ground (Esc cancels) |
| F5 | Clear the area |
| F8 | Exit |

The area is saved in `settings/area.json`; Auto Sell, Auto Horn, the Combo, the Chisel
spending limit, Showcase mode, Fast finish, the chosen rarities, Auto Totem, Gear swap (with the gear
to put back), the Discord webhook and
the window position in
`settings/dig.json`.
Each session leaves a log in `logs/`. **Zip logs**, under Misc in Settings,
puts them all in one ZIP in `bin/` to share.

### Charm Chisel

1. Open the backpack on the Charms tab, with Shift Lock off.
2. In the window, switch to **Chisel**, press **Pick** and click the Charm's card
   in the game (Esc cancels).
3. Choose the minimum number of pips and, for each stat, the rank it must reach
   and on how many of its pips (when the Charm can roll several of the same).
   A percentage stat (%) and a flat stat (+) are separate rows. "Any rank" only
   asks for the stat to be there; "No target" ignores it. Other pips do not
   matter. Set the spending limit too. A Chisel also changes how many pips the
   Charm has.
4. Press **Start** (or F1). The macro clicks the pencil and Yes, reads the price
   from the button and stops when the target is reached, when money runs short
   or when the next Chisel would go over the limit. **Stop** (or F1) ends it
   after the current Chisel. The card must be fully visible in the list.

If you set an Auto Sell limit at or below the number of items the game does not
sell (favourites, crates, tools), selling cannot bring the count down and the
macro stops.

## Tools

In `tools/`, for researching the game and checking changes (their messages are
in Spanish):

- `Explorer.ahk`: F6 saves the game's whole interface, F7 records the minigame
  and F9 records the camera, the character and objects appearing in the world.
- `Overlay.ahk`: the overlay on its own, with F5 to test walking to a point.
- `ReplayAim.ahk`: runs an F7 recording through the macro's aim.

## Layout

- `DigMacro.ahk`: entry point.
- `shared/Dig*.ahk`: the macro (window, minigame, aim, turning, walking, area,
  overlay, Auto Sell, hotbar, Auto Horn, Auto Totem, Gear swap, reconnect, Charm Chisel,
  Showcase, Discord, update check).
- `shared/Memory.ahk`, `Read.ahk`, `Process.ahk`, `OffsetsRemote.ahk`,
  `Http.ahk`: memory and offsets reader, from XTernal.
- `shared/OffsetsRepair.ahk`: checks and repairs the downloaded offsets.
- `data/charms.json`: the pips each Charm can roll, taken from the Charms page
  of the [official DIG wiki](https://dig.miraheze.org/wiki/Charms).
- `library/JSON.ahk`: third-party library.

## Warning

Automating Roblox with external programs is against its Terms of Use and can
get the account suspended. Use it at your own risk.

## Licence

This project is a derivative work of **OpenMacro XTernal**, Copyright (c) 2026
(@anorexc), and is distributed under the same licence: **GNU Affero General
Public License, version 3.0 only (AGPL-3.0-only)**. See [`LICENSE`](LICENSE) and
[`NOTICE`](NOTICE), which must always accompany the code.

- You may use, study, modify and redistribute it, as long as your version is
  also published under AGPL-3.0 with its complete source code.
- It cannot be built into closed software, and the copyright, licence and
  attribution notices in the files cannot be removed.
- `library/` contains third-party code under its own licence.
