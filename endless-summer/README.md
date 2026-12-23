# Endless Summer

BeamNG.drive mod that turns any map into a green summer jungle, deserts and snow included: green ground covered with low leafy plants, palms and tropical bushes everywhere, a clear sky. Roads, dirt tracks and beaches stay. Everything goes back when it is switched off.

The code and textures are written from scratch. The palms and leafy plants are the game's own, from Jungle Rock Island. They are used by path, not copied into the mod.

**Status: 0.3.** 0.2 was tried in the game on Utah: ground, leafy plants, palms and sky all showed, but it ran at about 1 FPS and ended with "Out of video memory". The old conifers also stayed beside the palms. The likely causes, found in the code and not measured in the game: the engine rebuilt all terrain textures once per ground material, and there were up to 20 ground plant layers. 0.3 rebuilds the terrain once, lets all green ground share one set of textures, has at most 5 ground plant layers and fewer kinds of palms, and starts on Low. 0.3 has only run against the fake engine in `tests/`, not in the game yet.

## Install

1. Put `EndlessSummer.zip` into the game's `mods` folder in place of the old one. Do not unpack it. Restart the game.
2. Load a map, open UI Apps, add **Endless Summer**.
3. Press **Summer is OFF** to switch it on. The game freezes for a moment while the ground is rebuilt, then the jungle grows outwards from the camera over a few seconds.

A key can be bound under Options > Controls > Gameplay.

Settings saved by 0.2 are not used: everything starts on Low, without moss on rocks.

If the frame rate drops, set **Ground plants** to Low first, then **Palms and jungle**.

## Known limits

- Only the look changes. Sand still drives like sand.
- Plants can poke through a dirt track that lies on the same ground material as the land around it.
- Low plants grow only on the map's terrain, not on static meshes such as Utah's cliffs.
- Low plants grow on the four largest green materials of a map.
- Palm trunks stop a car, bushes do not.

## If something looks wrong

The line under the main button says how many ground materials turned green, how many carry leafy plants, how many palms and bushes stand and how many old trees were taken out. If a frame took longer than 0.3 s, the slowest one and its cause are shown too. For more, run `extensions.endlessSummer.report()` in the console (GE Lua). It writes how each ground material was treated and the video memory in use to `beamng.log`.

## Development

```
python3 tools/make_textures.py   # redraw the textures (numpy, scipy, pillow)
python3 tests/test_mod.py        # tests (lupa, pillow)
python3 tools/build.py           # make EndlessSummer.zip
```
