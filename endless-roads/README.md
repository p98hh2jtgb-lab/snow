# Endless Roads

BeamNG.drive mod for videos: a new look for any bridge, a road closed by a meteor, a big jump over trains with a wavy course full of moving things behind it, new surfaces for dirt roads, and a city that is built round the drive you recorded. Everything goes back when it is switched off.

It was a part of [Endless Summer](../endless-summer) until 1.9. Each works without the other, and both can be on together. The code and textures are written from scratch.

**Status: 2.0, not tried in the game yet** (only against the fake engine in `tests/`, in a browser and in ray-traced pictures). The bridges, the jump, the slow motion and the closed road of Endless Summer 1.9 worked in the game.

## Install

1. Close the game. Put `EndlessRoads.zip` in the game's `mods` folder and do not unpack it. An `EndlessSummer` zip older than 2.0 has to go, it does the same things.
2. Load a map, open UI Apps, add **Endless Roads**.
3. Press the switch at the top right of the panel. **Numpad 6** hides the panel and brings it back. Endless Summer has numpad 5.

Places and settings of Endless Summer 1.9 are taken over the first time.

## Bridges

- **Close it here**: stop on a road first. White start lines in front of the car, low barriers and a ROAD CLOSED board behind it, and behind those a smoking meteor in a crater. 2.0 has no flames any more, more room behind the car, lower barriers and far fewer triangles, because this scene cost too many frames.
- **The bridge under my car** gets one of eight looks: old stone, red brick, royal, seaside, timber, Japan garden, racing, night lights. The bridge itself is not moved or changed, the new parts lie round it. No other bridge changes.
- **Remember them**: bridges put on a map with the World Editor come back after **Clear Cache**. The list lies in `settings/endlessRoads_bridges.json`.

## Jump

1. Stop where the start should be, with the nose of the car where you want to jump. Flat ground works too.
2. Press **Build it here**. **Speed you need** is in the panel and on the sign before the ramp.

- **Harder than in 1.9:** the ramp is lower, so the car has to be faster. For 6 trains the sign says 150 km/h (it was 115), for 12 trains 205 (it was 150). Below some 93 % of that it does not get across.
- **Two new tracks up to the ramp:** a drag strip with concrete walls, or the orange plastic track of a toy car.
- **A wavy course after the jump** instead of the wrecked ridge: green hills and dips where a car rolls over easily, 410 m at least, down to the bottom. Hammers turn and swing over it, fists come out of blocks when a car is in front of them, and cannons aim at the car and shoot balls at it. All of them really push and dent the car.
- **Slow motion in the air**, and for how many seconds. **Repair cars at the start**: a broken car that comes to the START is made whole and rolls on, and REPAIRED! bursts out on the screen, also while the panel is hidden.
- After a jump the metres stand on the screen. A car that falls into the lava blows up.
- Trees, houses and walls of the map in the way are hidden for as long as the jump stands. Nothing is deleted.

## Roads

Dirt roads become **asphalt**, **fresh black**, **cracked** or **red** asphalt, **gravel** or **soil**, or stay as they are. The tyres get the grip that goes with it. The dirt drawn on the ground as decal roads gets the same colour.

## Scene

Builds another place round exactly the same drive. The first one is a **city**.

1. Press **Start recording**, drive and jump as you like (30 m to 3 km), press the button again. The mod keeps where the wheels went, each jump and what the car hit. The game records its own replay at the same time.
2. Choose **City**. A street lies where the car drove, houses, shops, lamps and parked cars stand along it. The map's trees, houses and grass there go away while the city is on.
3. **Play my drive** plays the replay in the city: every jump is exactly the same. Or press **Car to the start** and drive it yourself.

The ground under the wheels stays the one of the map, so the car jumps as it did before. The street is only to be seen, 6 cm above it. That also means: hills of the map stay, so open places look best, and where the car hit something of the map there is a concrete column in the street.

One drive is kept for each map, in `settings/endlessRoads_scenes.json`.

## Known limits

- The jump needs a car that reaches the speed on the sign within its run-up. A slower one can start further back.
- Buildings of the map longer than 60 m, cliffs and tunnels are not taken out of the way.
- What moves on the course goes through things other than the car of the player.
- A replay switches the keys of the car off while it plays, and takes away cars that were not there when it was recorded. That is how the game does it.
- An old dirt decal that has its picture and its shape in one file can only be tinted.
- The new surface of a bridge lies 3 to 4 cm above the old one.

## If something looks wrong

The page **Info** has the frame rate after each part, measured once. A part that takes the game below 30 FPS and below 60 % of what it had before is switched off again (**Protect my FPS**). For more, run `extensions.endlessRoads.report()` in the console (GE Lua). It writes what the mod sees on this map to `beamng.log`.

## Development

```
python3 tools/make_textures.py   # redraw the textures (numpy, scipy, pillow), needs ../endless-summer
python3 tests/test_mod.py        # tests (lupa, pillow), one of them with ../endless-summer
python3 tools/build.py           # make EndlessRoads.zip
```

How to point the lamps of the bridge was learned from [BeamNG.Earth](https://github.com/TecnaGamer/BeamNG.Earth) (MIT). No code was copied.
