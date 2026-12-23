# Endless Summer

BeamNG.drive mod that turns any map into a green summer jungle, deserts and snow included: green ground covered with low leafy plants, palms and tropical bushes everywhere, a clear sky. Roads, dirt tracks and beaches stay. Everything goes back when it is switched off.

The code and textures are written from scratch. The palms and leafy plants are the game's own, from Jungle Rock Island. They are used by path, not copied into the mod.

**Status: 0.7, not tried in the game yet** (only against the fake engine in `tests/`). 0.6 was tried in the game on a Utah-like map with an 8 GB card: 98 to 120 FPS and no old conifers to be seen, but fresh tyre tracks appeared only when the car stopped.

New in 0.7:

- **Tyre tracks in real time:** the wheels now lay decals, the kind the world editor places by hand. The engine shows such a decal in the next picture. 0.5 and 0.6 drew the tracks as decal roads. In the open source version of the engine a road is shown half a second after its last change, and tracks change all the time while the car drives.
- A track ends under the tyre, at most half a tyre width from its middle, at any speed.
- The rear wheels leave no second track in the one of the front wheels, so there is less to draw.

Since 0.6:

- **Old trees:** the plants stand in the map's own Forest object. 0.5 made a second one, and conifers stayed.

Since 0.5:

- **No dust on grass:** the green ground gets the game's own `GRASS` ground model, so the tyres throw up bits of grass and have the grip of grass. Dirt tracks, sand beaches and roads keep theirs.
- Tyre tracks stay until the mod is switched off or the map ends. After about 3 km on grass the oldest go.
- Tall things the mod did not recognise as trees are listed in the panel after **Still standing**.

The parts come on one after the other and the frame rate is measured after each. A part that takes the game below 30 FPS and below 60 % of what it had before is switched off again (**Protect my FPS**). The numbers are under the main button of the panel.

## Install

1. Close the game. Delete every older `EndlessSummer` zip from the game's `mods` folder, also copies like `EndlessSummer (1).zip`, and put the new one there. Do not unpack it.
2. Load a map, open UI Apps, add **Endless Summer**.
3. Press **Summer is OFF** to switch it on. The parts come one by one, about 2 seconds each. The panel must say **Endless Summer 0.7**.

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
