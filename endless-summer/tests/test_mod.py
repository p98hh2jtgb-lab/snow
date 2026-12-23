"""Runs the mod's Lua against a small fake of the engine: python3 tests/test_mod.py (needs lupa, pillow)."""
import json, re, unittest
from pathlib import Path
from lupa.luajit21 import LuaRuntime
from PIL import Image

MOD = Path(__file__).resolve().parent.parent / 'mod'
Image.MAX_IMAGE_PIXELS = None

ENGINE = r'''
objects, byName, nextId, calls = {}, {}, 0, { reloadTerrain = 0, materialReload = 0, setTerrain = 0 }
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
function O:delete() objects[self.id] = nil if self.name then byName[self.name] = nil end end
function O:flush() end
function O:reload() calls.materialReload = calls.materialReload + 1 end
function O:postApply() end
function O:addObject() end
function createObject(class, name, f)
  nextId = nextId + 1
  local o = setmetatable({ id = nextId, class = class, f = f or {} }, O)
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
function reloadTerrainMaterials() calls.reloadTerrain = calls.reloadTerrain + 1 end
function loadJsonMaterialsFile(path) loadedMaterials = path createObject('Material', 'endlessSummer_grass', { version = '1.5' }) end
function getMissionFilename() return mission or '' end
function log(level, tag, msg) events[#events + 1] = level .. ' ' .. msg end
function ui_message() end
guihooks = { trigger = function(name, data) lastState = data end }
function jsonReadFile(p) return files[p] end
function jsonWriteFile(p, t) local c = {} for k, v in pairs(t) do c[k] = v end files[p] = c end
sky = { cloud = 0.6, fog = 0.002, time = 0.4 }
core_environment = {
  getCloudCover = function() return sky.cloud end, setCloudCover = function(v) sky.cloud = v end,
  getFogDensity = function() return sky.fog end, setFogDensity = function(v) sky.fog = v end,
  getTimeOfDay = function() return { time = sky.time } end, setTimeOfDay = function(t) sky.time = t.time end,
}
function layer(name, gm)
  return createObject('TerrainMaterial', nil, { internalName = name, groundmodelName = gm,
    baseColorBaseTex = '/levels/x/' .. name .. '.png', baseColorBaseTexSize = '2048' })
end
function level(size, water)
  mission = '/levels/johnson_valley/main.level.json'
  createObject('TerrainMaterialTextureSet', 'set', { baseTexSize = size .. ' ' .. size, macroTexSize = '1024 1024', detailTexSize = '1024 1024' })
  local t = createObject('TerrainBlock', 'theTerrain', { materialTextureSet = 'set' })
  t.mats = { layer('desert_sand', 'SAND'), layer('rock_cliff', 'ROCK'), layer('asphalt', 'ASPHALT'),
    layer('dirt_road', 'DIRT'), layer('BeachSand', 'SAND'), layer('grass_dry', 'GRASS'), layer('snow_deep', 'SNOW') }
  if water then createObject('WaterPlane', 'sea') end
  createObject('Material', 'dry_bush', { version = '1.5', alphaTest = '1', baseColorFactor = '1 0.5 1 1', baseColorMap = '/levels/x/art/bush.png' })
  createObject('Material', 'palm_leaves', { alphaTest = '1', diffuseColor = '1 1 1 1', colorMap = 'x.dds' })
  createObject('Material', 'street_sign', { version = '1.5', alphaTest = '1', baseColorFactor = '1 1 1 1', baseColorMap = '/levels/tree_valley/art/sign.png' })
  createObject('Material', 'tree_bark', { version = '1.5', alphaTest = '0', baseColorFactor = '1 1 1 1' })
end
function snapshot()
  local out = {}
  for id = 1, nextId do
    local o = objects[id]
    if o and o.name ~= 'endlessSummer_grass' then
      local keys = {}
      for k in pairs(o.f) do keys[#keys + 1] = k end
      table.sort(keys)
      for _, k in ipairs(keys) do if o.f[k] ~= '' then out[#out + 1] = id .. ' ' .. k .. '=' .. o.f[k] end end
    end
  end
  return table.concat(out, '\n') .. string.format('\n%.6f %.6f', sky.cloud, sky.fog)
end
function frames(n) for _ = 1, n do M.onUpdate(0.05) end end
function terrainField(name, key)
  for _, o in pairs(objects) do if o.f.internalName == name then return o.f[key] end end
end
function coverLayers()
  local out = {}
  for _, o in pairs(objects) do if o.class == 'GroundCover' then out[#out + 1] = o.f['layer#0'] end end
  table.sort(out)
  return table.concat(out, ' ')
end
function errors()
  local out = {}
  for _, e in ipairs(events) do if e:sub(1, 1) == 'E' then out[#out + 1] = e end end
  return table.concat(out, '\n')
end
'''


class ModTest(unittest.TestCase):
    def start(self, size=1024, water=False):
        self.lua = LuaRuntime()
        self.lua.execute(ENGINE)
        self.source = (MOD / 'lua/ge/extensions/endlessSummer.lua').read_text()
        self.lua.globals().level(size, water)
        self.load()
        self.g = self.lua.globals()
        return self.g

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
        self.set('enabled', True)
        g.frames(50)
        self.assertNotEqual(g.snapshot(), before)
        self.assertIn('es_meadow_b_1024', g.terrainField('desert_sand', 'baseColorBaseTex'))
        self.assertIn('es_moss_b_1024', g.terrainField('rock_cliff', 'baseColorBaseTex'))
        self.assertIn('es_meadow_b_1024', g.terrainField('snow_deep', 'baseColorBaseTex'))
        self.assertEqual(g.terrainField('asphalt', 'baseColorBaseTex'), '/levels/x/asphalt.png')
        self.assertEqual(g.terrainField('dirt_road', 'baseColorBaseTex'), '/levels/x/dirt_road.png')
        self.assertEqual(g.coverLayers(), 'BeachSand desert_sand grass_dry snow_deep')
        self.assertEqual(g.byName['dry_bush'].f['baseColorFactor'], '0.6000 0.5000 0.4800 1.0000')
        self.assertEqual(g.byName['street_sign'].f['baseColorFactor'], '1 1 1 1')
        self.assertAlmostEqual(g.sky.cloud, 0.15)
        self.assertIsNone(g.lastState.error)
        self.set('enabled', False)
        g.frames(50)
        self.assertEqual(g.snapshot(), before)
        self.assertEqual(g.calls.reloadTerrain, 2)

    def test_quick_off_on_off_keeps_the_originals(self):
        g = self.start()
        before = g.snapshot()
        for on in (True, False, True, False):
            self.set('enabled', on)
        g.frames(50)
        self.assertEqual(g.snapshot(), before)

    def test_beach_stays_sandy_only_with_water(self):
        g = self.start(water=True)
        self.set('enabled', True)
        self.assertEqual(g.terrainField('BeachSand', 'baseColorBaseTex'), '/levels/x/BeachSand.png')
        self.set('beaches', False)
        self.assertIn('es_meadow', g.terrainField('BeachSand', 'baseColorBaseTex'))

    def test_changing_one_setting_leaves_the_rest_alone(self):
        g = self.start()
        self.set('enabled', True)
        reloads = g.calls.reloadTerrain
        self.set('grass', 3)
        self.set('sky', False)
        self.assertEqual(g.calls.reloadTerrain, reloads)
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
        g.frames(50)
        summer = g.snapshot()
        g.M.onEditorBeforeSaveLevel()
        self.assertEqual(g.snapshot(), before)
        g.M.onEditorAfterSaveLevel()
        g.frames(80)
        self.assertEqual(re.sub(r'(?m)^\d+ ', '', g.snapshot()), re.sub(r'(?m)^\d+ ', '', summer))
        g.M.onSerialize()
        self.assertEqual(g.snapshot(), before)
        self.load()
        g.frames(80)
        self.set('enabled', False)
        g.frames(50)
        self.assertEqual(g.snapshot(), before)

    def test_level_end_and_next_level(self):
        g = self.start()
        self.set('enabled', True)
        g.M.onClientEndMission()
        self.assertEqual(g.coverLayers(), '')
        g.M.onClientStartMission('x')
        g.frames(80)
        self.assertNotEqual(g.coverLayers(), '')

    def test_odd_texture_size_is_left_alone(self):
        g = self.start(size=16384)
        self.set('enabled', True)
        self.assertEqual(g.terrainField('desert_sand', 'baseColorBaseTex'), '/levels/x/desert_sand.png')

    def test_no_level(self):
        g = self.start()
        g.mission = ''
        self.set('enabled', True)
        self.assertEqual(g.calls.reloadTerrain, 0)

    def test_textures_have_the_size_their_name_says(self):
        self.start()
        lua = self.source
        for kind in ('lush', 'meadow', 'moss'):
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
