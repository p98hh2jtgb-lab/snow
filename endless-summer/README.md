# Endless Summer

BeamNG.drive mod that turns any map into a green summer jungle, deserts and snow included: green ground covered with low leafy plants, palms and tropical bushes everywhere, a clear sky. Roads, dirt tracks and beaches stay. Everything goes back when it is switched off.

The code and textures are written from scratch. The palms and leafy plants are the game's own, from Jungle Rock Island. They are used by path, not copied into the mod.

**Status: 0.9, not tried in the game yet** (only against the fake engine in `tests/`). 0.8 was tried in the game on a Utah-like map with an 8 GB card: 97 FPS standing, about 60 while the tyres left tracks, back to normal within a second on asphalt. The panel showed 3.6 ms per frame for the tracks.

New in 0.9:

- **Leaving tracks no longer slows the game down as it did.** 0.7 and 0.8 set the material of the prints again for every single one. In the open source version of the engine that builds the whole material anew each time. Now it is set once, when the tracks are switched on.
- The panel splits the time for the tracks: all of it, and in brackets the prints and the old stretches.

Since 0.8:

- **Tyre tracks cost the same however far you drive.** The engine sorts and copies every decal near the camera for every frame, and 0.7 added about 3 per metre, up to 6000. Now only the last stretch behind the car is made of decals, a few hundred. About 20 m behind the car they turn into decal roads, which lie ready in video memory.
- Looking up whether a wheel is on a road is about 30 times faster on big maps, and the roads are prepared while the mod switches on, not when the car gets there.

Since 0.7:

- **Tyre tracks in real time:** a track ends under the tyre, at most half a tyre width from its middle, at any speed. 0.5 and 0.6 drew it as one growing decal road, which the engine shows only half a second after its last change.

Since 0.6:

- **Old trees:** the plants stand in the map's own Forest object. 0.5 made a second one, and conifers stayed.

Since 0.5:

- **No dust on grass:** the green ground gets the game's own `GRASS` ground model, so the tyres throw up bits of grass and have the grip of grass. Dirt tracks, sand beaches and roads keep theirs.
- Tyre tracks stay until the mod is switched off or the map ends. After about 3 to 5 km on grass the oldest go.
- Tall things the mod did not recognise as trees are listed in the panel after **Still standing**.

The parts come on one after the other and the frame rate is measured after each. A part that takes the game below 30 FPS and below 60 % of what it had before is switched off again (**Protect my FPS**). The numbers are under the main button of the panel.

## Install

1. Close the game. Delete every older `EndlessSummer` zip from the game's `mods` folder, also copies like `EndlessSummer (1).zip`, and put the new one there. Do not unpack it.
2. Load a map, open UI Apps, add **Endless Summer**.
3. Press **Summer is OFF** to switch it on. The parts come one by one, about 2 seconds each. The panel must say **Endless Summer 0.9**.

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

The line under the main button says how many ground materials turned green, how many carry leafy plants, how many palms and bushes stand and how many old trees were taken out. If old trees are left, the names after **Still standing** say which. The frame rates after each part are below it. They were measured once, right after the part came on, usually with the car standing. They do not change while you drive. For more, run `extensions.endlessSummer.report()` in the console (GE Lua). It writes how each ground material was treated and the video memory in use to `beamng.log`.

## Development

```
python3 tools/make_textures.py   # redraw the textures (numpy, scipy, pillow)
python3 tests/test_mod.py        # tests (lupa, pillow)
python3 tools/build.py           # make EndlessSummer.zip
```
