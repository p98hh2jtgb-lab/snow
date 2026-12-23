# Endless Summer

BeamNG.drive mod that turns any map into a green summer jungle, deserts and snow included: green ground covered with low leafy plants, palms and tropical bushes everywhere, a clear sky. Roads, dirt tracks and beaches stay. Everything goes back when it is switched off.

The code and textures are written from scratch. The palms and leafy plants are the game's own, from Jungle Rock Island. They are used by path, not copied into the mod.

**Status: 0.4, not tried in the game yet** (only against the fake engine in `tests/`). In the game on Utah, the green ground alone ran at the normal 90 to 120 FPS. As soon as palms and ground plants came it fell to 1 FPS, and it stayed at 14 FPS after switching off, with the time spent waiting for the graphics card. The cause is not proven. The main suspect is that every 256 m of the map had its own Forest object (64 and more), which stayed behind empty. 0.4 uses a single one.

0.4 also switches its parts on one after the other and measures the frame rate after each. A part that takes the game below 30 FPS and below 60 % of what it had before is switched off again (**Protect my FPS**). The numbers are at the bottom of the panel, so one screenshot of it shows which part is slow.

## Install

1. Close the game. Delete every older `EndlessSummer` zip from the game's `mods` folder, also copies like `EndlessSummer (1).zip`, and put the new one there. Do not unpack it.
2. Load a map, open UI Apps, add **Endless Summer**.
3. Press **Summer is OFF** to switch it on. The parts come one by one, about 2 seconds each. The bottom of the panel must say **Endless Summer 0.4**.

A key can be bound under Options > Controls > Gameplay.

Settings saved by older versions are not used: everything starts on Low, without moss on rocks.

If the frame rate drops, set **Ground plants** to Low first, then **Palms and jungle**.

## Known limits

- Only the look changes. Sand still drives like sand.
- Plants can poke through a dirt track that lies on the same ground material as the land around it.
- Low plants grow only on the map's terrain, not on static meshes such as Utah's cliffs.
- Low plants grow on the four largest green materials of a map.
- Palm trunks stop a car, bushes do not.

## If something looks wrong

The line under the main button says how many ground materials turned green, how many carry leafy plants, how many palms and bushes stand and how many old trees were taken out. The frame rates after each part are at the bottom. For more, run `extensions.endlessSummer.report()` in the console (GE Lua). It writes how each ground material was treated and the video memory in use to `beamng.log`.

## Development

```
python3 tools/make_textures.py   # redraw the textures (numpy, scipy, pillow)
python3 tests/test_mod.py        # tests (lupa, pillow)
python3 tools/build.py           # make EndlessSummer.zip
```
