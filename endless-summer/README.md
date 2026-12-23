# Endless Summer

BeamNG.drive mod that turns any map into a green summer jungle or a golden autumn forest, deserts and snow included. In summer: green ground covered with low leafy plants, palms and tropical bushes everywhere, a clear sky. In autumn: golden ground under fallen leaves, yellow birches, beeches and oaks, a low sun and falling leaves. Dirt roads become asphalt, gravel or dark soil, or stay as they are. Muddy rivers turn turquoise, blue or green, or into lava that blows cars up. Paved roads and beaches stay. Everything goes back when it is switched off.

The code and textures are written from scratch. The palms and leafy plants are the game's own, from Jungle Rock Island, the autumn trees from East Coast USA. They are used by path, not copied into the mod.

**Status: 1.9, its new parts not tried in the game yet** (only against the fake engine in `tests/`, in a browser and in ray-traced pictures). The jump, the slow motion and the repair of 1.8 work in the game. 1.5 ran at 106 FPS on an 8 GB card, 108 without the mod, and put placed bridges back.

New in 1.9:

- **The road is closed behind the car**, for the start of a video. Stop on a bridge or any other road, open the page **Bridges** and press **Close it here**. In front of the car there are white start lines on the asphalt and nothing else. Two metres behind it stand cones, concrete barriers and a ROAD CLOSED board over the whole width of the road. Behind those a burning meteor lies in a crater of lava, and a lorry stands on its nose. It follows a bend. The meteor needs some 25 m of road behind the car. **Open again** takes it all away. The place is kept for each map.
- **A wrecked ridge after the jump** instead of the earth of 1.8: a broken dirt road on burnt rock, high above a lake of lava, winding downhill to the bottom, 390 m at least and 18 to 36 m wide. It has broken slabs, trenches with steel plates over them, turning saw blades, boulders, logs, ledges, fires, gantries, and yellow signs that show the metres.
- **Houses, walls and other things of the map below the jump go away** for as long as it stands, and so does what they were solid with. Nothing is deleted. What is longer than 60 m, cliffs, tunnels and bridges you placed stay.
- **The repair at the START looks like a comic:** tools whirl round the car, a star bursts behind it, and REPAIRED! jumps out above it. The green light, the green cross and the frame on the road are gone, there are white start lines instead.
- Fixed: the error `placed.lua:96: attempt to index local 'box'`, when an object of the map went away while the mod searched for placed bridges.

Since 1.8:

- **The start is where the car stands** when you press **Build it here**, and the jump goes where its nose points. The car is not taken anywhere else. With a cliff far enough ahead (some 80 to 400 m, depending on the number of trains) the ramp ends at its edge. When the edge is nearer, the run-up goes out over it on pillars.
- **The slow motion lasts 2 seconds** from the take-off, on your clock and not on that of the game. **It lasts** sets it from 1 to 15 seconds.
- **Repair cars at the start** (on by default): a broken car that comes to the START is repaired and rolls on as fast as it came.

Since 1.7, **the big jump** over trains or lorries that stand side by side above lava:

1. Stop where the start should be, with the nose of the car where you want to jump. Flat ground works too.
2. Open the page **Jump** and press **Build it here**. The mod measures the ground ahead of the car and builds everything to fit: a smooth run-up, the ramp, the trains, the lava below, and the way down. Trees and rocks of the forest in the way are taken out for as long as the jump stands.
3. **Speed you need** is in the panel and on the sign before the ramp.

- **How many**: 2 to 12. The more, the longer the gap and the faster you have to be.
- **Slow motion in the air**: how slow. A speed you choose yourself in the meantime stays.
- **Ring of fire**: above the train in the middle. It is solid, so hit the middle of it.
- After a jump the metres stand on the screen in big letters, also while the panel is hidden. Signs along the landing show them too.
- **Car to the start** puts the car back and repairs it, for the next take. **Take it away** removes the jump.
- A car that falls into the lava blows up. The trains and lorries are solid and do not break.
- The place is kept for each map. To move the jump, stop somewhere else and press **Build it here** again.

Since 1.6:

- **Numpad 5 hides the panel**, all of it, and brings it back. The button with the eye in the panel does the same. The key can be changed under Options > Controls > Gameplay. The game uses numpad 5 to centre the camera. With the mod it does only the panel.
- **The panel has pages:** Weather, Nature, Bridges, Jump, Roads and Info. Each bridge is a picture.
- **Eight bridges** instead of four. Only the old stone one was kept. All have walls as high as those of the stone bridge, lamps along both sides and decorations on the posts, and none has a steel frame above the road:
  - **Old stone**: a cobbled street, a balustrade, lanterns with flower baskets, urns, stone arches.
  - **Red brick**: brick walls and arches, double lamps, flower troughs.
  - **Royal**: white marble, a red road, golden lamps, wide arches.
  - **Seaside**: painted tiles, terracotta, flower pots, small lighthouses at both ends.
  - **Timber**: planks, wooden walls, ropes, barrels, a trestle of beams below.
  - **Japan garden**: red wood, stone slabs, paper lanterns, cherry blossom.
  - **Racing**: walls with arrows and chequers, floodlights, flags, stacks of tyres. No fence.
  - **Night lights**: white, with lines that glow blue and pink in the dark.
- A bridge that had a design in 1.5 keeps the number: red towers become **Seaside**, white arches become **Royal**, racing and old stone stay.

Since 1.5:

- **Keep bridges I placed** (on by default): the mod remembers bridges put on a map with the World Editor and puts them back at the same place when they are gone, for example after **Clear Cache**. Drive over a placed bridge once and the panel counts its pieces. Pieces that touch it and come from the same folder are remembered with it. It works with the summer switched off too.
- What still stands is left alone, so nothing stands twice. A bridge that you move or delete in the editor and save is moved or forgotten here too. **Forget** in the panel empties the list of the map.
- The list lies in `settings/endlessSummer_bridges.json` in the user folder. Clear Cache should leave that folder alone. A copy of the file is a backup.

Since 1.4:

- **One bridge gets a new look**, the one under your car. It gets a new road, new walls and lamps that shine at night.
- The bridge itself is not moved or changed, the new parts lie round it. **Back to how it was** takes them away. No other bridge changes.
- The mod remembers the bridge of each map. To choose another one, stand on that one and press a design.

Since 1.3:

- **Summer** and **Autumn** are the two pictures on the page **Weather**. Summer looks as before.
- **Autumn** has golden ground with fallen leaves, golden grass, bracken and small yellow and red shrubs, and a forest of ten kinds of trees and bushes, about two thirds of them yellow. The map's own bushes turn golden, conifers stay green.
- **Autumn weather:** the time goes to late afternoon (a night stays night), with a few clouds and haze over the far hills. Switching autumn off puts the time, clouds and fog back, unless you changed them yourself.
- **Falling leaves** round the camera, with a switch of their own. None fall at night, in tunnels or under roofs.
- The far picture of a tree comes from its shape, not from its leaf material, so far trees would stay green. The mod makes coloured copies of the ten shapes in the game's temp folder (`temp/endlessSummer`). **The first time autumn comes on, the game stops for up to two seconds for each of them** while it takes the far pictures. They are kept, so the next time is quick.

Since 1.2:

- **Rivers and water** has a fifth choice, **Lava**: rivers, lakes, the sea and waterfalls glow and flow slowly.
- **A car that touches lava explodes**: it is thrown up, parts fly off, the fuel tank blows up and it goes on burning in the lava. This goes for every car, also traffic. A reset repairs it and gives it one second to get away. People on foot are safe.
- To the game lava is still water, which would put the fire out at once. A small part (`lua/vehicle/extensions/endlessSummer/lava.lua`) that runs in the cars only while lava is on keeps the fire alive.

Since 1.1:

- **Rivers and water** can be **Lagoon** (turquoise, the default), **Blue**, **Green** or **As is**. It works on rivers, lakes and the sea. Waterfalls stay white. Depth, current and how cars float do not change.
- The panel says how many rivers and other waters the map has. A dry river bed has none, so nothing changes there.

Since 1.0:

- **Dirt roads** can be **Asphalt** (the default), **Gravel**, **Soil** (dark, like a jungle path) or **As is**. With asphalt and gravel the tyres get the grip that goes with it, and asphalt gives no dust.
- Two things change: the ground materials that are dirt roads (named like one, or lying mostly under the map's roads), and the dirt drawn on the ground as decal roads, such as tyre ruts. The decal roads keep their shape and get the colour of the new road.
- The page **Info** lists which ground materials became roads and which were left alone.

Since 0.9:

- **Leaving tracks does not slow the game down.** The material of the prints is set once, when the tracks are switched on, not again for every print.

Since 0.8:

- **Tyre tracks cost the same however far you drive.** The engine sorts and copies every decal near the camera for every frame, and 0.7 added about 3 per metre, up to 6000. Now only the last stretch behind the car is made of decals, a few hundred. About 20 m behind the car they turn into decal roads, which lie ready in video memory.
- Looking up whether a wheel is on a road is about 30 times faster on big maps, and the roads are prepared while the mod switches on, not when the car gets there.

Since 0.7:

- **Tyre tracks in real time:** a track ends under the tyre, at most half a tyre width from its middle, at any speed. 0.5 and 0.6 drew it as one growing decal road, which the engine shows only half a second after its last change.

Since 0.6:

- **Old trees:** the plants stand in the map's own Forest object. 0.5 made a second one, and conifers stayed.

Since 0.5:

- **No dust on grass:** the green ground gets the game's own `GRASS` ground model, so the tyres throw up bits of grass and have the grip of grass. Sand beaches and paved roads keep theirs.
- Tyre tracks stay until the mod is switched off or the map ends. After about 3 to 5 km on grass the oldest go.
- Tall things the mod did not recognise as trees are listed in the panel after **Still standing**.

The parts come on one after the other and the frame rate is measured after each. A part that takes the game below 30 FPS and below 60 % of what it had before is switched off again (**Protect my FPS**). The numbers are on the page **Info**.

## Install

1. Close the game. Delete every older `EndlessSummer` zip from the game's `mods` folder, also copies like `EndlessSummer (1).zip`, and put the new one there. Do not unpack it.
2. Load a map, open UI Apps, add **Endless Summer**.
3. Press the switch at the top right of the panel. The parts come one by one, about 2 seconds each. The page **Info** must say **Version 1.9**.

Numpad 5 shows and hides the panel. A key that switches the summer on and off can be bound under Options > Controls > Gameplay.

Settings saved by older versions are not used: everything starts on Low, without moss on rocks.

If the frame rate drops, set **Ground plants** to Low first, then **Palms and jungle** (**Autumn forest** in autumn).

## Known limits

- Tyre tracks show only on the green terrain, not on roads, bridges or static meshes, and only for the car you drive.
- Plants can poke through a dirt track that lies on the same ground material as the land around it.
- Low plants grow only on the map's terrain, not on static meshes such as Utah's cliffs.
- Low plants grow on the four largest green materials of a map.
- An old dirt decal that has its picture and its shape in one file can only be tinted, so it may not match the new road exactly.
- The dirt edge that belongs to a paved road stays as it is.
- The colour of water changes for the whole map, also for ponds that are meant to be dirty. With lava every one of them blows cars up.
- Lava glows in the picture but gives no light to the banks at night. Cars float and sink in it as in water.
- The new surface of the bridge lies 3 to 4 cm above the old one, so there is a small edge at both ends. Everything on it is solid. The pillars of the old bridge keep their look, they can show between the new arches or legs.
- Bridges painted with the forest brush of the editor are not remembered, and a bridge from a mod only comes back while that mod is installed.
- The jump needs a car that reaches the speed on the sign within its run-up of 110 to 400 m. A slower car can take a run from behind the start. Buildings longer than 60 m are not taken out of the way.
- The barriers of the closed road are as wide as the road: up to its edge or wall, or as wide as the map's own data says where it is level with the grass. On open ground they are 14 m wide.
- Trunks stop a car, bushes do not.
- With **Autumn trees replace old** off, the map's own trees turn golden near the camera and stay green far away.

## If something looks wrong

If a dirt road did not change, look at the line **Dirt roads** on the page **Info**: the names after **Left alone** are the ground materials the mod did not touch.

The page **Info** says how many ground materials turned green, how many carry leafy plants, how many palms and bushes stand and how many old trees were taken out. If old trees are left, the names after **Still standing** say which. The frame rates after each part are below it. They were measured once, right after the part came on, usually with the car standing. They do not change while you drive. For more, run `extensions.endlessSummer.report()` in the console (GE Lua). It writes how each ground material was treated and the video memory in use to `beamng.log`.

If the panel says that there is no bridge under the car, drive to the middle of the bridge and press the design again.

If autumn trees are green, the panel says how many kinds could not be coloured. The log says why.

## Development

```
python3 tools/make_textures.py   # redraw the textures (numpy, scipy, pillow)
python3 tests/test_mod.py        # tests (lupa, pillow)
python3 tools/build.py           # make EndlessSummer.zip
```

How to point the lamps of the bridge and how to colour the far trees was learned from [BeamNG.Earth](https://github.com/TecnaGamer/BeamNG.Earth), the first idea of the leaf colours from [rally-academy](https://github.com/p25marti/rally-academy), both MIT. No code was copied.
