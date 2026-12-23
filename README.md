# Hazy Memory

A fog of war for the overworld. Solid fog covers everywhere you have not been,
and everywhere you have been stays clear for good. Works on **Gen 1, Gen 2 and
Gen 3**, all 11 games.

- **Counted in tiles, not in screen.** Zooming out shows you more fog, not more
  map.
- **It remembers.** A tile that has been inside your circle is never
  fogged again, whatever you change later. The memory is part of your save file.
- **Landmarks stand out.** Buildings are soft dark silhouettes in the fog, with or
  without TILT. Nothing else shows.
- **People, overworld Pokémon and items are hidden.** You find them by going
  there.
- **Everywhere:** towns, routes, caves, buildings.
- **A round mini-map** that fills in as you explore.

Only the picture changes. Trainers, wild Pokémon, items and scripts all work
as they always did under the fog: a trainer can still spot you out of it.

## Install

**Easiest:** in the game's launcher, use **Import mod .zip** (or drag
`Hazy-Memory-0.1.0.zip` onto the game window).

**Manually:** unzip it into a `Hazy-Memory` folder inside the game's `mods`
folder.

## Options

| Option | Values | |
|---|---|---|
| HAZY MEMORY | **ON** / OFF | OFF: no fog, and nothing new is remembered |
| FOG | THIN / **FOGGY** / DENSE | how far you see, below |
| NIGHT FOG | ON / **OFF** | ON: you see 3 tiles less at night |
| SHOW MINI-MAP | OFF / **START MENU** / OVERWORLD / BOTH | when it is on screen |
| MAP THEME | **POKE BALL** / GREAT BALL / ULTRA BALL / MASTER BALL | the colours of the mini-map's rim |
| MAP CORNER | **TOP LEFT** / TOP RIGHT / BOTTOM LEFT / BOTTOM RIGHT | |

| | You see | At night, with NIGHT FOG |
|---|---|---|
| THIN | 11 tiles | 8 tiles |
| FOGGY | 9 tiles | 6 tiles |
| DENSE | 6 tiles | 3 tiles |

Flying with Free Roam's FLIGHT, you see **2 tiles farther** on every setting:
it is a better view from up there. Not with NIGHT FOG on, though.

At the FIT zoom the edge of a widescreen is about 8 to 10 tiles away, so THIN
shows mostly once you zoom out.

## Mini-map

The map you are on, with you in the middle. Gold dots are doors and ways out
you have cleared.

## Good to know

- **Dark caves.** In the GBA games an unlit cave shows you a small circle, so
  only that much is cleared until you use FLASH. Red to Crystal darken the
  whole cave instead, and the fog there is dark to match.
- **Trainers who spot you** come into sight and stay in sight.
- **3D views** (voxel mods and other render pipelines) draw the world
  themselves: the fog is not drawn there. The mini-map still works.
- **New towns from other mods:** their buildings are found from their doors.

## Works with

It needs none of these. Each one it finds, it works with:

- **[Free Roam](https://github.com/Theeohn/Free-Roam):** your circle
  follows you off the grid at any angle, and is 2 tiles wider while you fly.
- **[WoobleSpawns](https://github.com/poooooby/g1r_modern_spawns):** Night Fog
  follows its day and night.
- **[Day & Night](https://github.com/somekindawizard/rse-day-night):** a time
  locked in its TIME OF DAY option counts for Night Fog too.
- **[Vivid Worlds](https://github.com/poooooby/wilds-of-hoenn)** and
  **[Vivid Worlds OG](https://github.com/poooooby/vivid-worlds-og):** their
  overworld Pokémon are hidden by the fog.

## For mod makers

`mod:find("Hazy-Memory")` gives you `exports` (`apiVersion` 1).

**Your mod changes the time of day?** On Gen 1 and 2, return your period from
the engine's `world.tod` hook and Night Fog follows it. On any generation you
can also say so directly:

```lua
mod.events:on("game.ready", function()
  local hazy = mod:find("Hazy-Memory")
  if hazy and hazy.exports.registerTimeSource then
    hazy.exports.registerTimeSource("my_mod", function()
      return isNightInMyMod and "night" or "day"
    end)
  end
end)
```

The function may return `"night"` / `"day"` (or the engine's `NITE`, `MORN`,
`DAY`), `true` for night / `false`, an hour from 0 to 23 (night is 20 to 4), or
nil for no answer. It is asked about once a second. The first answer wins:

1. sources registered here, newest first
2. the `world.tod` hook, when a mod is on it (Gen 1 and 2)
3. Day & Night's locked time (Ruby, Sapphire, Emerald)
4. WoobleSpawns' `exports.period()`
5. the game's own clock (Gen 2, and Ruby, Sapphire, Emerald)
6. the device's clock

| Export | |
|---|---|
| `registerTimeSource(id, fn)`, `unregisterTimeSource(id)` | as above |
| `isNight()` | true or false, and where the answer came from |
| `radius()` | how many tiles the player sees now |
| `isCleared(mapId, x, y)` | has the player cleared this tile? |
| `keepInSight(actor)` | keep someone in sight over the fog, for a scene |

## Tests

`tests/driver.lua` runs the checks inside the real game, `tests/stress.lua` a long
random walk against a second record; `tools/` holds what
`lib/landmark_data.lua` was worked out with. Both need the engine's source and
your own ROM.

## Credits

- **AverageConsumer**, for
  [Kanto Gear](https://github.com/AverageConsumer/kanto-gear) (MIT): the
  mini-map's terrain is adapted from its map widget. See
  `THIRD_PARTY_NOTICES.md`.
- **poooooby (Wooble)**, for
  [WoobleSpawns](https://github.com/poooooby/g1r_modern_spawns), whose
  published day and night Night Fog can follow.
- **BOIS CLUB GAMES, LLC**, for the
  [recomp](https://github.com/bryanthaboi/gen1recomp) this is built for.

MIT License, see `LICENSE`. No game art or ROM data is included.
