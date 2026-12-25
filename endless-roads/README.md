# Endless Roads

BeamNG.drive mod for videos: a new look for any bridge, a road closed by a meteor, a big jump over trains with a broken road and cannons behind it, real surfaces for dirt roads, five lands that rise round the drive you recorded, and a pin that brings your car back. Everything goes back when it is switched off.

It was a part of [Endless Summer](../endless-summer) until 1.9. Each works without the other, and both can be on together. The code and textures are written from scratch.

**Status: 2.1, not tried in the game yet** (only against the fake engine in `tests/`, in a browser and in ray-traced pictures). The bridges, the jump, the slow motion and the closed road of Endless Summer 1.9 worked in the game.

## Install

1. Close the game. Put `EndlessRoads.zip` in the game's `mods` folder and do not unpack it. An `EndlessSummer` zip older than 2.0 has to go, it does the same things.
2. Load a map, open UI Apps, add **Endless Roads**.
3. Press the switch at the top right of the panel. **Numpad 6** hides the panel and brings it back. Endless Summer has numpad 5.

Places and settings of Endless Summer 1.9 are taken over the first time.

## The pin

**Save this place** keeps where the car stands and how. **Back to it** brings the car back there at any time, repaired. One place for each map, kept after the game is closed. Both work while the mod is switched off, and both can get a key under Options > Controls > Gameplay.

## Bridges

- **Close it here**: stop on a road first. White start lines in front of the car, low barriers and a ROAD CLOSED board behind it, and behind those a smoking meteor in a crater.
- **The bridge under my car** gets one of eight looks: old stone, red brick, royal, seaside, timber, Japan garden, racing, night lights. The bridge itself is not moved or changed, the new parts lie round it. No other bridge changes.
- **Remember them**: bridges put on a map with the World Editor come back after **Clear Cache**. The list lies in `settings/endlessRoads_bridges.json`.

## Jump

1. Stop where the start should be, with the nose of the car where you want to jump. Flat ground works too.
2. Press **Build it here**. **Speed you need** is in the panel and on the sign before the ramp.

- **Two tracks up to the ramp:** a race track with fresh asphalt and red and white kerbs, or rusty plates of steel on a red lattice.
- **The start:** drive onto the green frame before the barrier. A broken car is made whole there in half a second (**Repair cars at the start**), then the barrier opens. It closes again behind the car.
- **After the jump** comes a wide, wavy road of old cracked asphalt with red and white water barriers on both sides. Cannons aim at the car and shoot heavy balls at it. They push and dent the car.
- **Slow motion in the air**, and for how many seconds.
- After a jump the metres stand on the screen. A car that falls into the lava blows up.
- Trees, houses and walls of the map in the way are hidden for as long as the jump stands. Nothing is deleted.

## Roads

Dirt roads become **asphalt**, **gravel**, **soil**, a **mountain** road of old cracked asphalt, **concrete** or **cobbles**, or stay as they are. The tyres get the grip that goes with it. The dirt drawn on the ground as decal roads gets the same surface.

## Scene

Puts another land round exactly the same drive: **red canyon**, **snow peaks**, **volcanoes**, **golden dunes** or **green mountains**.

1. Press **Start recording**, drive and jump as you like (30 m to 3 km), press the button again. The mod keeps where the wheels went, each jump and what the car hit. The game records its own replay at the same time.
2. Choose a land. Mountains rise on both sides of the way, up to 190 m from it, and all the ground of the map gets the same picture, so there is no edge to see. The map's trees, houses, grass and painted roads near the way go away while the land is there.
3. **Play my drive** plays the replay in that land: every jump is exactly the same. Or press **Car to the start** and drive it yourself.

The ground under the wheels stays the one of the map, with its shape and its grip, so the car jumps as it did before. That also means: hills and cliffs of the map stay. Where the car hit something of the map there is a rock. Endless Summer leaves the ground and the plants alone as long as a land is there.

One drive is kept for each map, in `settings/endlessRoads_scenes.json`.

## Known limits

- The jump needs a car that reaches the speed on the sign within its run-up. A slower one can start further back.
- Buildings of the map longer than 60 m, cliffs and tunnels are not taken out of the way.
- What moves on the course goes through things other than the car of the player.
- A replay switches the keys of the car off while it plays, and takes away cars that were not there when it was recorded. That is how the game does it.
- An old dirt decal that has its picture and its shape in one file can only be tinted.
- The new surface of a bridge lies 3 to 4 cm above the old one.

## If something looks wrong

The page **Info** has the frame rate after each part, measured once. A part that takes the game below 30 FPS and below 60 % of what it had before is switched off again (**Protect my FPS**). **Find it** hides one thing after the other for a moment (track, trains, road, lava, cannons, bridge, land, smoke, trees, grass) and lists the frame rate without each, the dearest first; nothing is built or deleted. **Smoke** switches off all smoke of the mod.

**FINISH** is shown on the screen once when the car comes down to the ground past the end of the big jump.

**Grass** (page Info) makes the square round the camera smaller in which the game grows plants, for the `GroundCover` objects of the map and of Endless Summer: Light 32 m, Lightest 22 m, Full as it was. As much grows on each square metre as before, so near the car it looks the same. The cost goes with the area: Endless Summer grows it up to 45, 55 or 70 m, so Light leaves 51, 34 or 21 % of the plants. The files of Endless Summer are not changed, and all of it comes back when this mod is switched off. For more, run `extensions.endlessRoads.report()` in the console (GE Lua). It writes what the mod sees on this map to `beamng.log`.

## Development

```
python3 tools/make_textures.py   # redraw the textures (numpy, scipy, pillow, pyoxipng), needs ../endless-summer
python3 tests/test_mod.py        # tests (lupa, pillow), one of them with ../endless-summer
python3 tools/build.py           # make EndlessRoads.zip
```

How to point the lamps of the bridge was learned from [BeamNG.Earth](https://github.com/TecnaGamer/BeamNG.Earth) (MIT). No code was copied. The photographs in `tools/photos` were made with an image generator.
