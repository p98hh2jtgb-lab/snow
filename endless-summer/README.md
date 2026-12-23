# Endless Summer

BeamNG.drive mod that turns any map into a green summer jungle, deserts and snow included: green ground covered with low leafy plants, palms and tropical bushes everywhere, a clear sky. Roads, dirt tracks and beaches stay. Everything goes back when it is switched off.

The code and textures are written from scratch. The palms and leafy plants are the game's own, from Jungle Rock Island. They are used by path, not copied into the mod.

**Status: 0.6, not tried in the game yet** (only against the fake engine in `tests/`). 0.5 was tried in the game on a Utah-like map with an 8 GB card: 76 to 91 FPS, tyre tracks visible on the grass, but they ended well behind the car and many old conifers were still standing.

New in 0.6:

- **Tyre tracks in real time:** the end of each track moves along under its wheel in every frame. In 0.5 a point was added only every 1.5 m, and after a bump the mod could take a wheel for one in the air and stop drawing. Now it asks the car for the real size of its tyres. All four corners of the car leave tracks, not only the rear.
- **Old trees:** the plants now stand in the map's own Forest object. 0.5 made a second one, and it seems that the game loads all trees of the map again into a new Forest, after the old ones had been taken out. That would explain the conifers that stayed, and also the 1 FPS of 0.2, which made 64 Forests. It is not proven until it is seen in the game.
- **Panel:** a part that is switched off and on quickly is listed once.

Since 0.5:

- **No dust on grass:** the green ground gets the game's own `GRASS` ground model, so the tyres throw up bits of grass and have the grip of grass. Dirt tracks, sand beaches and roads keep theirs.
- Tyre tracks stay until the mod is switched off or the map ends. After about 6 km the oldest go.
- Tall things the mod did not recognise as trees are listed in the panel after **Still standing**.

The parts come on one after the other and the frame rate is measured after each. A part that takes the game below 30 FPS and below 60 % of what it had before is switched off again (**Protect my FPS**). The numbers are under the main button of the panel.

## Install

1. Close the game. Delete every older `EndlessSummer` zip from the game's `mods` folder, also copies like `EndlessSummer (1).zip`, and put the new one there. Do not unpack it.
2. Load a map, open UI Apps, add **Endless Summer**.
3. Press **Summer is OFF** to switch it on. The parts come one by one, about 2 seconds each. The panel must say **Endless Summer 0.6**.

A key can be bound under Options > Controls > Gameplay.

Settings saved by older versions are not used: everything starts on Low, without moss on rocks.

If the frame rate drops, set **Ground plants** to Low first, then **Palms and jungle**.

## Known limits

- Tyre tracks show only on the green terrain, not on roads, bridges or static meshes, and only for the car you drive.
- Plants can poke through a dirt track that lies on the same ground material as the land around it.
- Low plants grow only on the map's terrain, not on static meshes such as Utah's cliffs.
- Low plants grow on the four largest green materials of a map.
- Palm trunks stop a car, bushes do not.

## If something looks wrong

The line under the main button says how many ground materials turned green, how many carry leafy plants, how many palms and bushes stand and how many old trees were taken out. If old trees are left, the names after **Still standing** say which. The frame rates after each part are below it. For more, run `extensions.endlessSummer.report()` in the console (GE Lua). It writes how each ground material was treated and the video memory in use to `beamng.log`.

## Development

```
python3 tools/make_textures.py   # redraw the textures (numpy, scipy, pillow)
python3 tests/test_mod.py        # tests (lupa, pillow)
python3 tools/build.py           # make EndlessSummer.zip
```
