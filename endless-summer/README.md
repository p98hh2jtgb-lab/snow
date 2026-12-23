# Endless Summer

BeamNG.drive mod that turns any map green: grass on desert sand and snow, 3D grass and flowers, greener bushes and trees, fewer clouds. Written from scratch, no code or art from other mods.

**Status: 0.1, not yet tried in the game.** The Lua is tested against a fake engine only.

## Install

1. Put `EndlessSummer.zip` into the game's `mods` folder. Do not unpack it.
2. Load a map, open UI Apps, add **Endless Summer**.
3. Press **Summer is OFF** to switch it on. The first time on a map can freeze for a few seconds while the game packs the textures.

A key can be bound under Options > Controls > Gameplay.

## Known limits

- Only the look changes. Sand still drives like sand.
- Roads made of decals keep their sandy edges.
- 3D grass grows only on the map's terrain, not on static meshes.
- Far away trees can keep their old colour.

## If something looks wrong

Run `extensions.endlessSummer.report()` in the console (GE Lua). It writes how each ground material was treated to `beamng.log`.

## Development

```
python3 tools/make_textures.py   # redraw the textures (numpy, scipy, pillow)
python3 tests/test_mod.py        # tests (lupa, pillow)
python3 tools/build.py           # make EndlessSummer.zip
```
