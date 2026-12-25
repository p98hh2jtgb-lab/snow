# Three Roads

BeamNG.drive mod for videos: three stunt tracks that build in front of your car — **Easy**, **Normal** and **Hard**. Each one is a long run-up, a ramp over a gap, a landing that runs to a **finish line**, and something that follows you the whole way: a giant beach ball on Easy, a wrecking ball on a chain on Normal, a giant boulder on Hard. Track 3 has the biggest jump of the three; you need the speed on the sign to clear it. Everything goes back when the mod is switched off.

The code and textures are written from scratch.

**Status: 1.0.0, not tried in the game yet** (only against the fake engine in `tests/`).

## Install

1. Close the game. Put `ThreeRoads.zip` in the game's `mods` folder and do not unpack it.
2. Load a map, open UI Apps, add **Three Roads**.
3. Press the switch at the top of the panel to build. **Numpad 7** hides the panel and brings it back.

The level and the place of the last build are kept for each map, in `settings/threeRoads.json`.

## The panel

- **Build the track** — the switch. Off takes the track away and leaves the map as it was.
- **Level** — Easy, Normal or Hard. The track in front of the car changes to that level.
- **Build here** — the track starts behind the car, with its nose to where the track should go. Stop on flat, open ground: if there is a hill or something of the map in the way, the panel says so and nothing is built.
- **Car to the start** — puts the car back at the start line.
- The rows show the gap to jump, the speed you need, the run-up, the landing to the finish, what follows you, and your longest jump so far.

## The tracks

- **Easy** — 24 m gap, about 100 km/h. A giant beach ball rolls after you and bounces.
- **Normal** — 44 m gap, about 135 km/h. A wrecking ball hangs from a chain and swings across the road.
- **Hard** — 76 m gap, about 175 km/h. A giant boulder rolls after you, fast.

The three tracks share the same kind of build — run-up, ramp, landing, finish — about two thirds the same, each with its own fun part: the gap gets bigger, the landing longer, the follow gets nastier. The speed on the sign before the ramp is what you need; take it with a run-up.

- Drive up the ramp and jump. The metres you cleared stand on the screen after the landing, and the best of the map is kept.
- The finish line is a chequered band across the landing with a white gate over it. Cross it to end the run.
- Trees, bushes and walls of the map in the way are hidden for as long as the track stands. Nothing is deleted; they come back when the track goes away.
- What follows you is told about your car when it gets close, and pushes it. Hit it and it flies back — a beach ball gives way easily, a boulder hardly at all.
- The game is paused: nothing moves, nothing jumps.

## Keys

Under Options > Controls the actions of the mod can get a key: **Build the track** (switch), **Build here** and **Three Roads panel** (numpad 7 out of the box).

## Known limits

- The track needs a car that reaches the speed on the sign within its run-up. A slower one can start further back.
- The landing is laid on the ground as it is; a steep hill under it is refused rather than cut.
- What follows you goes through things other than the car of the player.
- With the game paused the panel still works, but nothing on the track moves.

## Development

```
python3 tests/test_mod.py        # tests (lupa, pillow)
python3 tools/make_textures.py   # redraw the textures (pillow)
python3 tools/build.py           # make ThreeRoads.zip
```
