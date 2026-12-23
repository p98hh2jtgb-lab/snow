# Endless Summer

BeamNG.drive mod that turns any map into a green summer jungle, deserts and snow included: green ground covered with low leafy plants, palms and tropical bushes everywhere, a clear sky. Roads, dirt tracks and beaches stay. Everything goes back when it is switched off.

The code and textures are written from scratch. The palms and leafy plants are the game's own, from Jungle Rock Island. They are used by path, not copied into the mod.

**Status: 0.2.** Version 0.1 was tried in the game on Utah: the ground stayed sand and the sky part failed. Both are fixed here, and the jungle is new. 0.2 has only run against the fake engine in `tests/`, not in the game yet.

## Install

1. Put `EndlessSummer.zip` into the game's `mods` folder in place of the old one. Do not unpack it. Restart the game.
2. Load a map, open UI Apps, add **Endless Summer**.
3. Press **Summer is OFF** to switch it on. The jungle grows outwards from the camera over a few seconds, and the first time on a map can freeze for a moment.

A key can be bound under Options > Controls > Gameplay.

If the frame rate drops, set **Ground plants** to Low first, then **Palms and jungle**.

## Known limits

- Only the look changes. Sand still drives like sand.
- Plants can poke through a dirt track that lies on the same ground material as the land around it.
- Low plants grow only on the map's terrain, not on static meshes such as Utah's cliffs.
- Palm trunks stop a car, bushes do not.

## If something looks wrong

The line under the main button says how many ground materials turned green, how many carry leafy plants and how many palms and bushes stand. For more, run `extensions.endlessSummer.report()` in the console (GE Lua). It writes how each ground material was treated to `beamng.log`.

## Development

```
python3 tools/make_textures.py   # redraw the textures (numpy, scipy, pillow)
python3 tests/test_mod.py        # tests (lupa, pillow)
python3 tools/build.py           # make EndlessSummer.zip
```
