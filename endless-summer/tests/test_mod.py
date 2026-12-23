"""Runs the mod's Lua against a small fake of the engine: python3 tests/test_mod.py (needs lupa, pillow)."""
import json, re, unittest
from pathlib import Path
from lupa.luajit21 import LuaRuntime
from PIL import Image

MOD = Path(__file__).resolve().parent.parent / 'mod'
Image.MAX_IMAGE_PIXELS = None

ENGINE = r'''
objects, byName, nextId, calls = {}, {}, 0, { rebuild = 0, materialReload = 0, collision = 0 }
files, events, clock = {}, {}, 0
local O = {}
O.__index = O
function O:getField(k) return self.f[k] or '' end
function O:setField(k, i, v)
  assert(type(v) == 'string', k .. ' must be set as a string')
  if self.class == 'GroundCover' then self.f[k .. '#' .. i] = v else self.f[k] = v end
end
function O:getId() return self.id end
function O:getName() return self.name end
function O:getInternalName() return self.f.internalName end
function O:getMaterialCount() return #self.mats end
function O:getMaterial(i) return self.mats[i + 1] end
function O:registerObject(n) self.name = n byName[n] = self end
function O:delete()
  assert(not (self.items and next(self.items)), 'deleting a Forest with items hangs the game')
  objects[self.id] = nil if self.name then byName[self.name] = nil end
end
function O:flush() end
function O:reload() calls.materialReload = calls.materialReload + 1 end
function O:postApply() end
function O:addObject() end
function O:getPosition() return self.pos end
function O:getWorldBox() return self.box end
-- terrain: 1024 m square, the materials lie in 128 m stripes along x
local function stripe(p) return math.floor((p.x + 512) / 128) end
function O:getMaterialIdxWs(p) return stripe(p) end
function O:getHeight(p) return p.x > 384 and (p.x - 384) * 3 or 10 end
function O:updateMaterial(i, name)
  local mat = self.mats[i + 1]
  assert(mat.f.internalName == name, 'wrong terrain material index')
  dirty = true
  told[name] = true
end
-- roads and forests
function O:getEdgeCount() return #self.edges end
function O:getMiddleEdgePosition(i) return self.edges[i + 1] end
function O:getLeftEdgePosition(i) local e = self.edges[i + 1] return vec3(e.x + self.half, e.y, 0) end
function O:getData() return self end
function O:getItems() local out = {} for _, i in pairs(self.items) do out[#out + 1] = i end return out end
function O:createNewItem(data, m, scale)
  assert(data.class == 'TSForestItemData' and data.f.shapeFile:find('%.dae$'))
  local item = { data = data, pos = vec3(m.p.x, m.p.y, m.p.z), scale = scale,
    getPosition = function(i) return i.pos end,
    getData = function(i) return { getShapeFile = function() return i.data.f.shapeFile end } end }
  self:addItem(item)
  return item
end
function O:addItem(item) assert(not self.items[item]) self.items[item] = item end
function O:removeItem(item)
  assert(self.items[item], 'item is not in this forest')
  if not stubborn then self.items[item] = nil end
end

local V = {}
V.__index = V
function V:set(x, y, z) self.x, self.y, self.z = x, y, z end
function vec3(x, y, z) return setmetatable({ x = x, y = y, z = z }, V) end
function MatrixF() return { setFromEuler = function() end, setPosition = function(m, p) m.p = p end } end
function castRayStatic(from, dir, dist) -- one building at x 0..20, y 0..20
  local roof = from.x >= 0 and from.x < 20 and from.y >= 0 and from.y < 20 and 8 or 0
  return dist - roof
end
be = { reloadCollision = function() calls.collision = calls.collision + 1 end }
Sim = { getDataBlockSet = function() return { addObject = function() end } end }
core_terrain = { getTerrain = function() return byName.theTerrain end }
core_camera = { getPosition = function() return vec3(0, 0, 0) end }
function getAllVehicles() return { { getPosition = function() return vec3(-400, 100, 10) end } } end
hasJungle = true
FS = { findFiles = function(_, dir) return hasJungle and { dir .. 'main.materials.json' } or {} end }
function readFile(path) return hasJungle and path:find('jungle_rock_island') and jungleItems or nil end

function createObject(class, name, f)
  nextId = nextId + 1
  local o = setmetatable({ id = nextId, class = class, f = f or {} }, O)
  if class == 'Forest' then o.items = {} end
  objects[nextId] = o
  if name then o:registerObject(name) end
  return o
end
scenetree = {
  findObject = function(k) return byName[k] or objects[tonumber(k)] end,
  findObjectById = function(id) return objects[id] end,
  findClassObjects = function(class)
    local out = {}
    for id = 1, nextId do if objects[id] and objects[id].class == class then out[#out + 1] = tostring(id) end end
    return out
  end,
}
function loadJsonMaterialsFile(path)
  if path:find('endlessSummer/grass') then createObject('Material', 'endlessSummer_grass', { version = '1.5' }) end
  if path:find('jungle_rock_island/art/shapes/groundcover') then createObject('Material', 'plants_grasses_v2', { version = '1.5' }) end
end
function getMissionFilename() return mission or '' end
function log(level, tag, msg) events[#events + 1] = level .. ' ' .. msg end
function ui_message() end
guihooks = { trigger = function(name, data) lastState = data end }
function jsonReadFile(p) return files[p] end
function jsonWriteFile(p, t) local c = {} for k, v in pairs(t) do c[k] = v end files[p] = c end
sky = { cloud = 0.6, fog = 0.002, time = 0.4 }
core_environment = {
  getCloudCover = function() return sky.cloud, 'CloudLayer' end, -- newer versions return more than the value
  setCloudCover = function(v) sky.cloud = v end,
  getFogDensity = function() return sky.fog, 'LevelInfo' end,
  setFogDensity = function(v) sky.fog = v end,
  getTimeOfDay = function() return { time = sky.time } end, setTimeOfDay = function(t) sky.time = t.time end,
}
function layer(name, gm)
  return createObject('TerrainMaterial', nil, { internalName = name, groundmodelName = gm,
    baseColorBaseTex = '/levels/x/' .. name .. '.png', baseColorBaseTexSize = '2048',
    normalBaseTex = '/levels/x/' .. name .. '_nm.png', heightMacroTex = name == 'snow_deep' and '/levels/x/snow_h.png' or '' })
end
function level(size, water)
  mission = '/levels/johnson_valley/main.level.json'
  createObject('TerrainMaterialTextureSet', 'set', { baseTexSize = size .. ' ' .. size, macroTexSize = '1024 1024', detailTexSize = '1024 1024' })
  createObject('SimGroup', 'MissionGroup')
  scenetree.MissionGroup = byName.MissionGroup
  local t = createObject('TerrainBlock', 'theTerrain', { materialTextureSet = 'set', squareSize = '0.5' })
  t.box = { minExtents = vec3(-512, -512, 0), maxExtents = vec3(512, 512, 400) }
  t.mats = { layer('desert_sand', 'SAND'), layer('rock_cliff', 'ROCK'), layer('asphalt', 'ASPHALT'),
    layer('dirt_road', 'DIRT'), layer('BeachSand', 'SAND'), layer('grass_dry', 'GRASS'), layer('snow_deep', 'SNOW'),
    layer('dirt_loose', 'DIRT_DUSTY') }
  shown, told, dirty = {}, {}, false
  for _, m in ipairs(t.mats) do shown[m.f.internalName] = m.f.baseColorBaseTex end
  -- a dirt track along the whole of the stripe that is called dirt_loose, and one across the desert
  for i, line in ipairs({ { 448, -512, 448, 512, 30 }, { -450, -512, -450, 512, 4 } }) do
    local road = createObject('DecalRoad', 'track' .. i, { drivability = '1' })
    road.edges, road.half = { vec3(line[1], line[2], 0), vec3(line[3], line[4], 0) }, line[5]
  end
  local forest = createObject('Forest', 'theForest')
  for i, shape in ipairs({ 'trees/trees_conifer/tree_pine_a', 'trees/Juniper/dry_bush_01', 'rocks/utah_rock_1', 'objects/streetlight' }) do
    forest:createNewItem(createObject('TSForestItemData', shape, { shapeFile = '/levels/Utah/art/shapes/' .. shape .. '.dae' }),
      { p = vec3(-500 + i * 10, 300, 12) }, 1)
  end
  if water then createObject('WaterPlane', 'sea').pos = vec3(0, 0, water) end
  createObject('Material', 'dry_bush', { version = '1.5', alphaTest = '1', baseColorFactor = '1 0.5 1 1', baseColorMap = '/levels/x/art/bush.png' })
  createObject('Material', 'palm_leaves', { alphaTest = '1', diffuseColor = '1 1 1 1', colorMap = 'x.dds' })
  createObject('Material', 'street_sign', { version = '1.5', alphaTest = '1', baseColorFactor = '1 1 1 1', baseColorMap = '/levels/tree_valley/art/sign.png' })
  createObject('Material', 'tree_bark', { version = '1.5', alphaTest = '0', baseColorFactor = '1 1 1 1' })
end
function snapshot()
  local out = {}
  for id = 1, nextId do
    local o = objects[id]
    -- materials, item types and emptied Forests of ours may stay
    if o and not (o.name or ''):find('^endlessSummer') and o.name ~= 'plants_grasses_v2' then
      local keys = {}
      for k in pairs(o.f) do keys[#keys + 1] = k end
      table.sort(keys)
      for _, k in ipairs(keys) do if o.f[k] ~= '' then out[#out + 1] = id .. ' ' .. k .. '=' .. o.f[k] end end
    end
  end
  for _, i in pairs(byName.theForest.items) do out[#out + 1] = i.data.name .. ' stands' end
  for name, tex in pairs(shown) do out[#out + 1] = name .. ' shows ' .. tex end
  table.sort(out)
  return table.concat(out, '\n') .. string.format('\n%.6f %.6f', sky.cloud, sky.fog)
end
-- After any change the engine builds the textures of the whole terrain again, once per frame. That is the slow part.
function render()
  if not dirty then return end
  dirty, calls.rebuild = false, calls.rebuild + 1
  for _, mat in ipairs(byName.theTerrain.mats) do
    if told[mat.f.internalName] then shown[mat.f.internalName] = mat.f.baseColorBaseTex end
  end
  told = {}
end
function frames(n) for _ = 1, n do M.onUpdate(0.05) render() end end
function terrainField(name, key)
  for _, o in pairs(objects) do if o.f.internalName == name then return o.f[key] end end
end
function jungleItemsPlanted()
  local out = {}
  for _, o in pairs(objects) do
    if o.class == 'Forest' and o.name:find('^endlessSummer') then for _, i in pairs(o.items) do out[#out + 1] = i end end
  end
  return out
end
function coverLayers()
  local out = {}
  covers = 0
  for _, o in pairs(objects) do
    if o.class == 'GroundCover' then
      covers = covers + 1
      if o.f['material#0'] ~= 'endlessSummer_grass' then out[#out + 1] = o.f['layer#0'] end
    end
  end
  table.sort(out)
  return table.concat(out, ' ')
end
function errors()
  local out = {}
  for _, e in ipairs(events) do if e:sub(1, 1) == 'E' then out[#out + 1] = e end end
  return table.concat(out, '\n')
end
'''


# Two definitions in the form of the game's items.level.json
JUNGLE_ITEMS = '\n'.join(json.dumps(d) for d in [
    {'class': 'Forest', 'name': 'theForest'},
    {'class': 'GroundCover', 'name': 'forest_plants', 'material': 'plants_grasses_v2', 'maxBillboardTiltAngle': 60, 'Types': [
        {'layer': 'Forest', 'billboardUVs': [0, 0.75, 0.25, 0.25], 'probability': 0.6, 'sizeMin': 0.4, 'sizeMax': 0.7, 'maxClumpCount': 3},
        {'layer': 'Forest', 'billboardUVs': [0, 0.5, 0.25, 0.25], 'probability': None, 'sizeMin': 0.3},
        {'billboardUVs': [0, 0, 1, 1]}, {}]},
    {'class': 'GroundCover', 'name': 'Forest_bushes2', 'material': 'plants_grasses_v2', 'Types': [
        {'layer': 'Forest', 'billboardUVs': [0.5, 0.5, 0.5, 0.5], 'sizeMin': 0.8, 'sizeMax': 1.4}] * 8},
])


class ModTest(unittest.TestCase):
    def start(self, size=1024, water=None, jungle=True):
        self.lua = LuaRuntime()
        self.lua.execute(ENGINE)
        g = self.lua.globals()
        g.hasJungle, g.jungleItems = jungle, JUNGLE_ITEMS
        g.jsonDecode = lambda text: self.lua.table_from(json.loads(text), recursive=True)
        g.package.path = str(MOD / 'lua/?.lua')
        self.source = (MOD / 'lua/ge/extensions/endlessSummer.lua').read_text()
        self.lua.globals().level(size, water)
        self.load()
        self.g = self.lua.globals()
        return self.g

    def grow(self):
        """Lets the mod work until the jungle stands."""
        for _ in range(3000):
            self.g.frames(1)
            if not self.g.package.loaded['ge/extensions/endlessSummer/jungle'].busy:
                return list(self.g.jungleItemsPlanted().values())
        self.fail('the jungle never gets finished')

    def settle(self):
        self.grow()
        self.g.frames(60)

    def load(self):
        self.lua.globals().M = self.lua.execute(self.source)
        self.lua.execute('M.onExtensionLoaded()')

    def set(self, key, value):
        self.g.M.set(key, value)

    def tearDown(self):
        self.assertEqual(self.lua.globals().errors(), '')

    def test_on_then_off_restores_everything(self):
        g = self.start()
        before = g.snapshot()
        self.set('rocks', True)
        self.set('enabled', True)
        self.assertGreater(len(self.grow()), 500)
        self.assertNotEqual(g.snapshot(), before)
        self.assertIn('es_lush_b_1024', g.shown['desert_sand'])
        self.assertIn('es_moss_b_1024', g.shown['rock_cliff'])
        self.assertIn('es_lush_b_1024', g.shown['snow_deep'])
        for track in ('asphalt', 'dirt_road', 'dirt_loose'):
            self.assertEqual(g.shown[track], f'/levels/x/{track}.png')
        self.assertEqual(g.terrainField('desert_sand', 'baseColorBaseTexSize'), '512')  # 256 m of 0.5 m squares
        self.assertEqual(g.coverLayers(), 'BeachSand desert_sand grass_dry snow_deep')
        self.assertEqual(g.byName['dry_bush'].f['baseColorFactor'], '0.6000 0.5000 0.4800 1.0000')
        self.assertEqual(g.byName['street_sign'].f['baseColorFactor'], '1 1 1 1')
        self.assertAlmostEqual(g.sky.cloud, 0.15)
        self.assertIsNone(g.lastState.error)
        self.set('enabled', False)
        self.settle()
        self.assertEqual(g.snapshot(), before)
        self.assertEqual(len(g.jungleItemsPlanted()), 0)

    def test_the_heavy_work_is_done_once(self):
        """0.2 rebuilt the terrain once per material and had two GroundCovers per layer: 1 FPS on the user's PC."""
        g = self.start()
        self.set('enabled', True)
        self.settle()
        self.assertEqual(g.calls.rebuild, 1)
        g.coverLayers()
        self.assertEqual(g.covers, 5)  # four with leafy plants, one with all the flowers
        flowers = g.byName['endlessSummer_cover_5'].f
        self.assertEqual(len({flowers[f'layer#{i}'] for i in range(8)}), 4)
        # all green ground uses the same textures, so the engine keeps one set
        for key in ('baseColorBaseTex', 'normalBaseTex', 'normalDetailTex'):
            self.assertEqual(len({g.terrainField(n, key) for n in ('desert_sand', 'grass_dry', 'snow_deep', 'BeachSand')}), 1, key)
        self.assertEqual(g.shown['rock_cliff'], '/levels/x/rock_cliff.png')
        self.set('beaches', False)  # switched off and on again within one frame
        self.settle()
        self.assertEqual(g.calls.rebuild, 2)

    def test_settings_of_an_older_version_are_dropped(self):
        g = self.start()
        g.files['settings/endlessSummer.json'] = self.lua.table_from({'enabled': True, 'grass': 3, 'jungle': 3, 'rocks': True})
        self.load()
        g.M.requestState()
        self.assertEqual((g.lastState.enabled, g.lastState.grass, g.lastState.rocks), (False, 1, False))
        self.set('grass', 2)
        self.load()
        g.M.requestState()
        self.assertEqual(g.lastState.grass, 2)

    def test_trees_that_do_not_go_get_no_palms(self):
        g = self.start(water=20)  # under water nothing else grows
        g.stubborn = True
        self.set('enabled', True)
        self.assertEqual(len(self.grow()), 0)
        self.assertEqual(g.lastState.counts.oldTrees, 0)
        g.stubborn = False
        g.byName['theForest']['items'] = self.lua.table()

    def test_slow_frames_are_reported(self):
        g = self.start()
        self.lua.execute('local real = os.clock; late = 0; os.clock = function() return real() + late end')
        self.load()
        self.set('enabled', True)
        g.late = 2
        g.frames(1)
        self.assertEqual(g.lastState.slowest, None)
        g.M.requestState()
        self.assertEqual(g.lastState.slowest.phase, 'ground')
        self.assertAlmostEqual(g.lastState.slowest.seconds, 2, delta=0.5)
        g.M.report()

    def test_editor_save_while_the_old_trees_come_back(self):
        g = self.start()
        before = g.snapshot()
        self.set('enabled', True)
        self.grow()
        self.set('enabled', False)
        g.M.onEditorBeforeSaveLevel()
        g.render()
        while g.M.onUpdate(0.05) or g.package.loaded['ge/extensions/endlessSummer/jungle'].busy: pass
        self.assertEqual(len(list(g.byName['theForest']['items'].keys())), 4)
        self.settle()
        self.assertEqual(g.snapshot(), before)

    def test_jungle_keeps_clear_of_roads_houses_water_and_cars(self):
        g = self.start(water=-5)
        self.set('jungle', 3)
        self.set('enabled', True)
        items = self.grow()
        self.assertIsNone(g.lastState.error)
        for i in items:
            x, y = i.pos.x, i.pos.y
            self.assertGreater(abs(x + 450), 4)                     # the track across the desert
            self.assertFalse(0 <= x < 20 and 0 <= y < 20)           # the building
            self.assertGreater((x + 400) ** 2 + (y - 100) ** 2, 64)  # the car
            self.assertFalse(-256 <= x < 0, 'asphalt or dirt road')
            self.assertLess(x, 384)                                 # the steep track
            self.assertLess(abs(i.pos.z - 10), 3)
        self.assertEqual({i.data.f['collidable'] for i in items}, {'0', '1'})
        spots = [(round(i.pos.x, 3), round(i.pos.y, 3)) for i in items]
        self.set('enabled', False)
        self.set('enabled', True)
        self.assertEqual(sorted(spots), sorted((round(i.pos.x, 3), round(i.pos.y, 3)) for i in self.grow()))
        # under the sea nothing grows, only the map's own trees are swapped
        g = self.start(water=20)
        self.set('enabled', True)
        self.assertLessEqual(len(self.grow()), 2)

    def test_old_trees_give_way_only_when_asked(self):
        g = self.start()
        self.set('enabled', True)
        self.grow()
        self.assertEqual(sorted(i.data.name for i in g.byName['theForest']['items'].values()), ['objects/streetlight', 'rocks/utah_rock_1'])
        self.set('swapTrees', False)
        self.grow()
        self.assertEqual(len(list(g.byName['theForest']['items'].keys())), 4)
        self.set('jungle', 0)
        self.settle()
        self.assertEqual(len(g.jungleItemsPlanted()), 0)

    def test_game_without_the_jungle_map(self):
        g = self.start(jungle=False)
        before = g.snapshot()
        self.set('enabled', True)
        self.grow()
        g.frames(1)
        self.assertIn('Jungle Rock Island', g.lastState.error)
        self.assertEqual(g.byName['endlessSummer_cover_1'].f['material#0'], 'endlessSummer_grass')
        self.assertIn('es_lush', g.shown['desert_sand'])
        self.set('enabled', False)
        self.settle()
        self.assertEqual(g.snapshot(), before)
        g.events = self.lua.table()

    def test_leafy_ground_copies_the_jungle_maps_plants(self):
        g = self.start()
        self.set('enabled', True)
        f = g.byName['endlessSummer_cover_1'].f
        self.assertEqual(f['material#0'], 'plants_grasses_v2')
        self.assertEqual(f['billboardUVs#0'], '0 0.75 0.25 0.25')
        self.assertEqual(f['billboardUVs#7'], '0.5 0.5 0.5 0.5')
        self.assertIsNone(f['billboardUVs#8'])
        self.assertAlmostEqual(float(f['probability#2']), 0.15)

    def test_material_names(self):
        self.start()
        classify = lambda *a: self.g.M.classify(*a)
        self.assertEqual(classify('rocky_dirt', 'DIRT_ROCKY', False, False), 'lush')
        self.assertEqual(classify('Sandstone', 'ROCK', False, True), 'moss')
        self.assertIsNone(classify('Sandstone', 'ROCK', False, False))
        self.assertIsNone(classify('gravel', 'GRAVEL', False, True))

    def test_quick_off_on_off_keeps_the_originals(self):
        g = self.start()
        before = g.snapshot()
        for on in (True, False, True, False):
            self.set('enabled', on)
            g.frames(14)  # switched off again while the jungle is still being planted
        self.settle()
        self.assertEqual(g.snapshot(), before)

    def test_beach_stays_sandy_only_with_water(self):
        g = self.start(water=-5)
        self.set('enabled', True)
        g.frames(20)
        self.assertEqual(g.shown['BeachSand'], '/levels/x/BeachSand.png')
        self.set('beaches', False)
        g.frames(20)
        self.assertIn('es_lush', g.shown['BeachSand'])

    def test_changing_one_setting_leaves_the_rest_alone(self):
        g = self.start()
        self.set('enabled', True)
        g.frames(20)
        updates = g.calls.rebuild
        self.set('grass', 3)
        self.set('sky', False)
        g.frames(20)
        self.assertEqual(g.calls.rebuild, updates)
        self.assertAlmostEqual(g.sky.cloud, 0.6)
        self.set('grass', 0)
        self.assertEqual(g.coverLayers(), '')

    def test_players_own_sky_is_kept(self):
        g = self.start()
        self.set('enabled', True)
        g.sky.cloud = 0.9
        self.set('enabled', False)
        self.assertAlmostEqual(g.sky.cloud, 0.9)
        self.assertAlmostEqual(g.sky.fog, 0.002)

    def test_lua_reload_and_editor_save(self):
        g = self.start()
        before = g.snapshot()
        self.set('enabled', True)
        self.grow()
        saved = lambda: re.sub(r'(?m)^\w+ shows .*\n', '', g.snapshot())  # what is in the objects, not on the screen
        content = lambda: sorted(re.sub(r'(?m)^\d+ ', '', g.snapshot()).splitlines())
        summer = content()
        g.M.onEditorBeforeSaveLevel()
        self.assertNotIn('endlessSummer', saved())
        self.assertIn('trees/trees_conifer/tree_pine_a stands', saved())
        g.M.onEditorAfterSaveLevel()
        g.frames(40)
        self.grow()
        self.assertEqual(content(), summer)
        g.M.onSerialize()
        self.assertNotIn('endlessSummer', saved())
        self.load()
        g.frames(40)
        self.grow()
        self.set('enabled', False)
        self.settle()
        self.assertEqual(g.snapshot(), before)

    def test_level_end_and_next_level(self):
        g = self.start()
        self.set('enabled', True)
        g.M.onClientEndMission()
        self.assertEqual(g.coverLayers(), '')
        g.M.onClientStartMission('x')
        g.frames(40)
        self.assertNotEqual(g.coverLayers(), '')
        self.assertGreater(len(self.grow()), 100)

    def test_odd_texture_size_is_left_alone(self):
        g = self.start(size=16384)
        self.set('enabled', True)
        g.frames(20)
        self.assertEqual(g.shown['desert_sand'], '/levels/x/desert_sand.png')

    def test_no_level(self):
        g = self.start()
        g.mission = ''
        self.set('enabled', True)
        g.frames(20)
        self.assertEqual(g.calls.rebuild, 0)

    def test_textures_have_the_size_their_name_says(self):
        self.start()
        lua = self.source
        for kind in ('lush', 'moss'):
            for size in re.findall(r'\[(\d+)\]', re.search(r'BASE_SIZES = (.*)', lua)[1]):
                self.check(f'es_{kind}_b_{size}.color.png', size)
        for size in re.findall(r'\[(\d+)\]', re.search(r'FINE_SIZES = (.*)', lua)[1]):
            for name in (f'es_macro_b_{size}.color.png', f'es_detail_b_{size}.color.png', f'es_detail_nm_{size}.normal.png'):
                self.check(name, size)

    def check(self, name, size):
        with Image.open(MOD / 'art/endlessSummer/terrain' / name) as img:
            self.assertEqual((img.size, img.mode), ((int(size),) * 2, 'RGB'), name)

    def test_json_files(self):
        self.start()
        for path in MOD.rglob('*.json'):
            json.loads(path.read_text())
        stage = json.loads((MOD / 'art/endlessSummer/grass/main.materials.json').read_text())['endlessSummer_grass']['Stages'][0]
        for key in ('baseColorMap', 'opacityMap'):
            self.assertTrue((MOD / stage[key].lstrip('/')).is_file())


if __name__ == '__main__':
    unittest.main()
