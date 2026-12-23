-- Endless Summer: turns any map green, deserts and snow included.
--
-- Independent parts, each with apply() and revert():
--   terrain  natural terrain materials get green textures (roads and beaches stay), dirt roads can become asphalt,
--            gravel or dark soil
--   grass    GroundCover objects grow low leafy plants and flowers on those materials
--   plants   dry bushes, grass and leaves are tinted green
--   trees    the map's own trees make room for the jungle
--   jungle   palms and tropical bushes all over the map (endlessSummer/jungle.lua)
--   sky      fewer clouds, less fog
--   jump     a run-up, a ramp, trains above lava and a landing at the place the player chose (endlessSummer/jump.lua)
--   water    rivers, lakes and the sea get a summer colour or become lava (endlessSummer/water.lua)
--   tracks   the player's tyres leave tracks on the green ground (endlessSummer/tracks.lua)
--   bridge   one bridge, chosen by the player, gets a new design (endlessSummer/bridge.lua)
--   closed   the road behind the car is closed by a meteor, with start lines in front (endlessSummer/closed.lua)
--   leaves   only in autumn: leaves fall round the camera (endlessSummer/leaves.lua)
-- There are two seasons, summer and autumn. In autumn the same parts make the ground, the plants and the forest golden
-- (endlessSummer/autumn.lua) and the sun low.
-- Everything is runtime only. Switching off puts the original values back.
-- The parts go on one after the other. The frame rate is measured after each, and a part that ruins it is
-- switched off again. The panel lists the numbers.

local util = require('ge/extensions/endlessSummer/util')
local autumn = require('ge/extensions/endlessSummer/autumn')
local bridge = require('ge/extensions/endlessSummer/bridge')
local closed = require('ge/extensions/endlessSummer/closed')
local jump = require('ge/extensions/endlessSummer/jump')
local jungle = require('ge/extensions/endlessSummer/jungle')
local leaves = require('ge/extensions/endlessSummer/leaves')
local placed = require('ge/extensions/endlessSummer/placed')
local tracks = require('ge/extensions/endlessSummer/tracks')
local water = require('ge/extensions/endlessSummer/water')
local field, hasAny, objectsOf = util.field, util.hasAny, util.objectsOf

local M = {}

local TAG = 'endlessSummer'
local SETTINGS_FILE = 'settings/endlessSummer.json'
local ART = '/art/endlessSummer/'
local GRASS_MATERIAL = 'endlessSummer_grass'
local AUTUMN_MATERIAL = 'endlessSummer_autumn_plants'
local COVER_PREFIX = 'endlessSummer_cover_'
local VERSION = '1.9'         -- same as in ui/modules/apps/EndlessSummer/app.json
local SETTINGS_VERSION = 4    -- settings saved by an older version are not used, they were too heavy
local MAX_LAYERS = 4          -- terrain layers with ground plants at once, each costs frame time
local PLANTS_PER_FRAME = 2    -- material reloads per frame, so switching does not freeze the game
local MEASURE_SKIP = 0.6      -- seconds left out after a change, before the frame rate is measured
local MEASURE_TIME = 1        -- seconds of measuring
local BAD_FPS = 30            -- a part is switched off when it takes the game below this ...
local BAD_SHARE = 0.6         -- ... and below this share of the frame rate it had before
local START_DELAY = 3       -- seconds after a level start before the map is changed

local DEFAULTS = {
  enabled = false,
  season = 1,       -- 1 summer, 2 autumn
  terrain = true,
  rocks = false,    -- moss on rocks and cliffs
  beaches = true,   -- keep beach sand on maps that have water
  roads = 1,        -- dirt roads: 0 as they are, else a number in ROAD_LOOKS
  grass = 1,        -- low ground plants: 0 off, 1 low, 2 medium, 3 high
  jungle = 1,       -- palms and tropical bushes, in autumn birches, beeches and oaks: 0 off, 1 low, 2 medium, 3 high
  swapTrees = true, -- the jungle takes the place of the map's own trees
  flowers = true,
  plants = true,
  sky = true,
  water = 1,        -- 0 as it is, else a number in LOOKS of water.lua
  bridge = 0,       -- the bridge the player chose: 0 as it is, else a number in DESIGNS of bridge.lua
  closed = false,   -- the closed road behind the place the player chose, and the start lines (endlessSummer/closed.lua)
  jump = 0,         -- the big jump at the place the player chose: 0 none, 1 over trains, 2 over lorries (endlessSummer/jump.lua)
  jumpCount = 6,    -- over how many
  slow = 2,         -- slow motion in the air: 0 none, 1 half the speed, 2 a quarter, 3 an eighth
  slowTime = 2,     -- for how many seconds from the take-off
  mend = true,      -- a broken car that comes to the START is repaired (endlessSummer/repair.lua)
  ring = false,     -- a ring of fire above them
  keep = true,      -- bridges the player placed are remembered and put back (endlessSummer/placed.lua), also with the summer off
  tracks = true,    -- tyre tracks on the green ground
  leaves = true,    -- falling leaves, only in autumn
  guard = true,     -- switch off a part that ruins the frame rate
}

-- Jungle Rock Island uses 600000 elements at radius 80 for its forest floor
local COVER_LEVELS = {
  { maxElements = 50000,  radius = 45 },
  { maxElements = 110000, radius = 55 },
  { maxElements = 220000, radius = 70 },
}

-- The leafy ground of the game's own Jungle Rock Island, read from its files when the mod is switched on.
local JUNGLE_LEVEL = '/levels/jungle_rock_island/'
local LEAFY = { { name = 'forest_plants', share = 1 }, { name = 'Forest_bushes2', share = 0.15 } }

-- Our own atlas: the flowers, and the grass for a game without that map. uv = its cell: x y width height
local OWN_GRASS = {
  { uv = '0 0 0.5 0.5',     p = 0.75, min = 0.22, max = 0.45, clump = 6, radius = 1.6 },
  { uv = '0.5 0 0.5 0.5',   p = 0.25, min = 0.35, max = 0.65, clump = 4, radius = 1.6 },
}
local OWN_FLOWERS = {
  { uv = '0 0.5 0.5 0.5',   p = 0.5, min = 0.25, max = 0.45, clump = 5, radius = 1.6 },
  { uv = '0.5 0.5 0.5 0.5', p = 0.5, min = 0.30, max = 0.55, clump = 4, radius = 1.6 },
}
-- The atlas for autumn: golden, half green and tall grass, bracken, and yellow, golden and red shrubs. Then asters.
local AUTUMN_PLANTS = {
  { uv = '0 0 0.25 0.5',      p = 0.34, min = 0.25, max = 0.50, clump = 6, radius = 1.6 },
  { uv = '0.25 0 0.25 0.5',   p = 0.18, min = 0.20, max = 0.42, clump = 5, radius = 1.6 },
  { uv = '0.5 0 0.25 0.5',    p = 0.15, min = 0.45, max = 0.80, clump = 4, radius = 1.4 },
  { uv = '0.75 0 0.25 0.5',   p = 0.08, min = 0.40, max = 0.65, clump = 3, radius = 1.5 },
  { uv = '0 0.5 0.25 0.5',    p = 0.09, min = 0.45, max = 0.85, clump = 2, radius = 1.5 },
  { uv = '0.25 0.5 0.25 0.5', p = 0.05, min = 0.40, max = 0.70, clump = 1, radius = 1 },
  { uv = '0.5 0.5 0.25 0.5',  p = 0.11, min = 0.45, max = 0.85, clump = 2, radius = 1.5 },
}
local AUTUMN_FLOWERS = { { uv = '0.75 0.5 0.25 0.5', p = 1, min = 0.35, max = 0.6, clump = 4, radius = 1.2 } }

-- Pixel sizes the textures ship in. A terrain texture must have exactly the size its texture set asks for.
local BASE_SIZES = { [512] = true, [1024] = true, [2048] = true, [4096] = true, [8192] = true }
local FINE_SIZES = { [512] = true, [1024] = true, [2048] = true }

-- How a painted terrain material looks and feels. The textures are es_<base or name>_b, `detail` is the grain close up.
-- `flat` takes the ruts and lumps of the old ground out of the picture.
local LOOKS = {
  lush = { macro = '0.12 0.18', detail = 'es_detail', size = 3, strength = '0.3 0', grip = 'GRASS' },
  moss = { macro = '0.12 0.18' }, -- rocks keep their own detail, so they still look like rock under the moss
  fall = { macro = '0.14 0.18', detail = 'es_leaves', size = 4, strength = '0.6 0', grip = 'GRASS' },
  fallRock = { base = 'fall', macro = '0.12 0.18' },
  asphalt = { macro = '0.06 0.08', detail = 'es_stone', size = 2, strength = '0.35 0', grip = 'ASPHALT', flat = true,
    tint = { 0.55, 0.70, 0.95 } },
  gravel = { macro = '0.1 0.12', detail = 'es_stone', size = 4, strength = '0.55 0', grip = 'GRAVEL', tint = { 0.85, 1, 1.2 } },
  soil = { macro = '0.15 0.15', detail = 'es_stone', size = 3, strength = '0.4 0', tint = { 0.55, 0.52, 0.48 } },
}
local ROAD_LOOKS = { 'asphalt', 'gravel', 'soil' }
local AUTUMN_LOOKS = { lush = 'fall', moss = 'fallRock' }
local FLAT = { normalMacroStrength = '0.1 0.1', normalDetailStrength = '0.5 0', aoMacroStrength = '0.2 0.2', aoDetailStrength = '0.2 0' }

local settings = {}
local active = {}     -- part name -> key it was applied with
local saved = {}      -- terrain: list of { id, field, value }
local painted = {}    -- terrain: the changed materials, { name, slots = { { block id, index } } }
local roadDirt = {}   -- the dirt materials of decal roads: { id, field, value }
local newGrip = false -- terrain: the physics have to read the ground again
local terrainQueue = {} -- "block index" -> { block id, index, name }, materials the engine has to read again
local survey = nil    -- by terrain material name: { share = of it under roads, area = square metres }, once per level
local change = nil    -- the change in progress: { todo = parts to switch on, part = the last one, fps = before it, ... }
local steps = {}      -- frame rates measured: { label, fps, wait = ms waiting for the graphics card, off }
local blocked = {}    -- part name -> key it was too slow with
local normalFps = nil -- the frame rate on this map without the mod
local needsReload = false -- the frame rate stayed low although the part is off
local lastFrame = nil
local leafy = nil     -- the ground plants read from Jungle Rock Island
local plants = {}     -- material id -> { field, value }
local plantQueue = {} -- { id, field, value }
local covers = {}     -- names of our GroundCover objects
local env = {}        -- number in ENV, or 'time' -> { before, set }
local startTimer = nil
local lastError = nil
local hidden = false             -- the panel is off the screen
local grounds = { roads = '', alone = '' } -- names of the ground materials that became a road and that were left alone
local counts = { water = 0, terrain = 0, roads = 0, decals = 0, grass = 0, plants = 0, jungle = 0, oldTrees = 0 }
local clock = os.clockhp or os.clock

-- helpers -------------------------------------------------------------------------------------

local function levelLoaded()
  return (getMissionFilename and getMissionFilename() or '') ~= ''
end

local function isAutumn() return settings.season == 2 end

-- Video memory in use, in the game's own words
local function videoMemory()
  local ok, usage = pcall(function() return jsonEncode(Engine.Render.getVRAMUsage()) end)
  return ok and tostring(usage) or 'unknown'
end

-- terrain -------------------------------------------------------------------------------------

local PAVED = { 'asphalt', 'concrete', 'tarmac', 'pavement', 'paving', 'cobble', 'brick', 'sidewalk',
  'runway', 'parking', 'rumble', 'metal', 'wood', 'plastic', 'rubber', 'glass', 'curb', 'kerb' }
local WAYS = { 'road', 'track', 'path', 'trail' }
local function isRail(name) return name:gsub('trail', ''):find('rail', 1, true) ~= nil end
local UNDER_ROADS = 0.3 -- a material with more than this share under roads is a road itself
local ROCKS = { 'rock', 'cliff', 'stone', 'boulder', 'slickrock', 'mountain' }
local CLIFFS = { 'cliff', 'boulder', 'slickrock', 'mountain' }
local OPEN_GROUND = { 'sand', 'dirt', 'mud', 'desert', 'dune', 'dust', 'soil', 'earth', 'clay', 'ground',
  'salt', 'playa', 'snow', 'ice', 'frost', 'forest', 'leaves', 'field' }

-- What a terrain material is: 'lush' or 'moss' for what turns green, 'road' for a dirt road, or nil to leave it alone.
-- The name counts first, because many maps give a road and a field the same groundmodel.
-- `share`: how much of the material lies under roads, 1 = as much as all of it.
function M.classify(name, groundmodel, keepBeaches, rocks, share)
  name, groundmodel, share = (name or ''):lower(), (groundmodel or ''):lower(), share or 0
  if hasAny(name, PAVED) then return nil end
  if name:find('grass', 1, true) then return 'lush' end
  local paved = hasAny(groundmodel, PAVED)
  if isRail(name) then return nil end
  if hasAny(name, WAYS) then return not paved and 'road' or nil end
  if name:find('beach', 1, true) and keepBeaches then return nil end
  name = name:gsub('sandstone', 'rock')
  local open = hasAny(name, OPEN_GROUND) and not hasAny(name, CLIFFS) -- "rocky_dirt" is ground, "dirt_cliff" is not
  if not open and hasAny(name, ROCKS) then return rocks and share <= UNDER_ROADS and 'moss' or nil end
  if paved then return nil end
  -- gravel is a road only where roads are, it can be a quarry or the bed of a river as well
  if name:find('gravel', 1, true) or groundmodel:find('gravel', 1, true) then return (open or share > 0.1) and 'road' or nil end
  if hasAny(groundmodel, WAYS) then return 'road' end
  if not open and hasAny(groundmodel, ROCKS) then return rocks and share <= UNDER_ROADS and 'moss' or nil end
  if open or groundmodel:find('grass', 1, true) or hasAny(groundmodel, OPEN_GROUND) then
    return share > UNDER_ROADS and 'road' or 'lush'
  end
  return nil
end

local function mapHasWater()
  return #(scenetree.findClassObjects('WaterPlane') or {}) > 0
    or #(scenetree.findClassObjects('WaterBlock') or {}) > 0
end

-- Dirt tracks are often painted with a material that has an innocent name such as "dirt_loose". It gives itself
-- away by where it lies: compare the area of roads on each material with the area of the material.
local function surveyTerrain()
  local out, area, roads = { share = {}, area = {} }, {}, {}
  local block = core_terrain.getTerrain()
  if not block then return out end
  local box, at = block:getWorldBox(), vec3(0, 0, 0)
  local lo, hi, n = box.minExtents, box.maxExtents, 120
  local cell = (hi.x - lo.x) * (hi.y - lo.y) / (n * n)
  local function add(sums, x, y, amount)
    at:set(x, y, 0)
    local i = block:getMaterialIdxWs(at)
    if i then sums[i] = (sums[i] or 0) + amount end
  end
  for i = 0, n - 1 do
    for k = 0, n - 1 do
      add(area, lo.x + (hi.x - lo.x) * (i + 0.5) / n, lo.y + (hi.y - lo.y) * (k + 0.5) / n, cell)
    end
  end
  for _, road in ipairs(objectsOf('DecalRoad')) do
    if (tonumber(field(road, 'drivability')) or 0) > 0 then
      util.walkRoad(road, 5, function(x, y, half) add(roads, x, y, half * 2 * 5) end)
    end
  end
  for i, size in pairs(area) do
    local mat = i >= 0 and i < block:getMaterialCount() and block:getMaterial(i)
    if mat then out.area[mat:getInternalName() or ''] = size end
  end
  for i, onRoad in pairs(roads) do
    local mat = i >= 0 and i < block:getMaterialCount() and block:getMaterial(i)
    if mat then out.share[mat:getInternalName() or ''] = onRoad / math.max(1, area[i] or 0) end
  end
  return out
end

-- Every material painted on the map, the largest first: { mat, id, name, kind, road, set, square, area, slots }
-- kind: 'lush' or 'moss' when it turns green. road: it is a dirt road
local function terrainLayers()
  local out, seen = {}, {}
  local keepBeaches = settings.beaches and mapHasWater()
  if not survey then
    local ok, found = pcall(surveyTerrain)
    if not ok then log('W', TAG, 'could not look for dirt tracks: ' .. tostring(found)) end
    survey = ok and found or { share = {}, area = {} }
  end
  for _, block in ipairs(objectsOf('TerrainBlock')) do
    local set, square = field(block, 'materialTextureSet'), tonumber(field(block, 'squareSize')) or 1
    for i = 0, block:getMaterialCount() - 1 do
      local mat = block:getMaterial(i)
      local id = mat and mat:getId()
      if id and not seen[id] then
        local name = mat:getInternalName() or ''
        local kind = M.classify(name, field(mat, 'groundmodelName'), keepBeaches, settings.rocks, survey.share[name])
        local road = kind == 'road'
        seen[id] = { mat = mat, id = id, name = name, set = set, square = square, kind = not road and kind or nil, road = road,
          area = survey.area[name] or 0, order = #out, slots = {} }
        out[#out + 1] = seen[id]
      end
      if id then table.insert(seen[id].slots, { block:getId(), i }) end
    end
  end
  table.sort(out, function(a, b)
    if a.area ~= b.area then return a.area > b.area end
    return a.order < b.order
  end)
  return out
end

-- "1024 1024" -> 1024, nil when it is missing or not square
local function pixelSize(set, name)
  local w, h = field(set, name):match('(%d+)%D+(%d+)')
  return w and w == h and tonumber(w) or nil
end

local function setTerrainField(layer, name, value)
  saved[#saved + 1] = { id = layer.id, field = name, value = field(layer.mat, name) }
  layer.mat:setField(name, 0, value)
end

-- Sand and dirt throw up dust under the wheels, grass and asphalt do not. The tyres get the grip that goes with it.
local function setGrip(layer, model)
  if not model or field(layer.mat, 'groundmodelName'):upper() == model then return end
  setTerrainField(layer, 'groundmodelName', model)
  newGrip = true
end

-- The engine measures texture sizes in terrain squares, which are not always 1 m
local function metres(layer, size) return tostring(math.max(1, math.floor(size / layer.square + 0.5))) end

local function paintPbr(layer, name)
  local set, look = scenetree.findObject(layer.set), LOOKS[name]
  local base = set and pixelSize(set, 'baseTexSize')
  if not BASE_SIZES[base] then
    log('W', TAG, 'terrain "' .. layer.name .. '" left alone: base texture size ' .. tostring(base))
    return false
  end
  setTerrainField(layer, 'baseColorBaseTex', ART .. 'terrain/es_' .. (look.base or name) .. '_b_' .. base .. '.color.png')
  setTerrainField(layer, 'baseColorBaseTexSize', metres(layer, 256))

  local macro = pixelSize(set, 'macroTexSize')
  if FINE_SIZES[macro] then
    setTerrainField(layer, 'baseColorMacroTex', ART .. 'terrain/es_macro_b_' .. macro .. '.color.png')
    setTerrainField(layer, 'baseColorMacroTexSize', metres(layer, 60))
    setTerrainField(layer, 'baseColorMacroStrength', look.macro)
  end

  local detail = pixelSize(set, 'detailTexSize')
  if FINE_SIZES[detail] and look.detail then
    setTerrainField(layer, 'baseColorDetailTex', ART .. 'terrain/' .. look.detail .. '_b_' .. detail .. '.color.png')
    setTerrainField(layer, 'baseColorDetailTexSize', metres(layer, look.size))
    setTerrainField(layer, 'baseColorDetailStrength', look.strength)
    setTerrainField(layer, 'normalDetailTex', ART .. 'terrain/' .. look.detail .. '_nm_' .. detail .. '.normal.png')
    setTerrainField(layer, 'normalDetailTexSize', metres(layer, look.size))
  end
  if look.flat then
    for key, value in pairs(FLAT) do setTerrainField(layer, key, value) end
  end
  return true
end

local function paintClassic(layer, name)
  setTerrainField(layer, 'diffuseMap', ART .. 'terrain/es_' .. (LOOKS[name].base or name) .. '_b_1024.color.png')
  setTerrainField(layer, 'diffuseSize', metres(layer, 256))
  return true
end

-- All green ground on a map uses the very same textures, and so do all dirt roads. The engine packs and keeps a set for
-- every different combination, so taking over the maps of the largest material of its kind saves video memory and loading time.
local SHARED = {}
for _, group in ipairs({ 'baseColor', 'normal', 'roughness', 'ao', 'height' }) do
  for _, scale in ipairs({ 'Base', 'Macro', 'Detail' }) do
    SHARED[#SHARED + 1] = group .. scale .. 'Tex'
    SHARED[#SHARED + 1] = group .. scale .. 'TexSize'
  end
  SHARED[#SHARED + 1] = group .. 'MacroStrength'
  SHARED[#SHARED + 1] = group .. 'DetailStrength'
end

local function copyLook(from, layer)
  for _, name in ipairs(SHARED) do
    local value = field(from.mat, name)
    if value ~= '' and value ~= field(layer.mat, name) then setTerrainField(layer, name, value) end
  end
  return true
end

-- setField alone changes nothing on screen: the block copies its materials' textures into its own arrays.
-- (reloadTerrainMaterials() alone left the old ground on screen when it was tried on Utah.)
local function readAgain(layers)
  for _, layer in ipairs(layers) do
    for _, slot in ipairs(layer.slots) do
      terrainQueue[slot[1] .. ' ' .. slot[2]] = { slot[1], slot[2], layer.name }
    end
  end
end

-- All materials in one frame. Whatever the number of calls, the next frame builds the textures of the whole
-- terrain again (0.5 to 3 s) and grows the ground plants anew. One material per frame did that for every
-- single material: 1 FPS, and the video memory filled up with copies.
local function updateTerrain()
  if not next(terrainQueue) then return end
  local queue = terrainQueue
  terrainQueue = {}
  for _, job in pairs(queue) do
    local block = scenetree.findObjectById(job[1])
    if block then block:updateMaterial(job[2], job[3]) end
  end
  if newGrip then be:reloadCollision() end
  newGrip = false
end

-- Dirt also lies on the ground as decal roads: tyre ruts, washed out soil, whole paths. They keep their shape, which
-- comes from their opacity map, and get the colour of the new road.
local DIRT = { 'dirt', 'mud', 'soil', 'sand', 'gravel', 'dust', 'clay', 'tiretrack', 'tire_track', 'tyretrack', 'tyre_track',
  'path', 'trail' }
local NO_DIRT = { 'line', 'paint', 'crack', 'skid', 'repair', 'water', 'puddle', 'grass', 'leaves', 'race', 'beach',
  'marker', 'invisible', 'snow' }

-- Is this the name of a decal road material that shows dirt?
function M.isDirt(name)
  name = name:lower()
  return hasAny(name, DIRT) and not (hasAny(name, NO_DIRT) or hasAny(name, PAVED) or isRail(name) or name:find(TAG:lower(), 1, true))
end

-- `sandStays`: the map keeps its beach, so what lies on the sand keeps its colour as well
local function paintDecalRoads(name, sandStays)
  local look, seen = LOOKS[name], {}
  local function set(mat, key, value, default)
    local before = field(mat, key)
    roadDirt[#roadDirt + 1] = { id = mat:getId(), field = key, value = before ~= '' and before or default }
    mat:setField(key, 0, value)
  end
  for _, road in ipairs(objectsOf('DecalRoad')) do
    local material = field(road, 'material')
    if not seen[material] then
      seen[material] = true
      local mat = M.isDirt(material) and not (sandStays and material:lower():find('sand', 1, true)) and scenetree.findObject(material)
      local pbr = mat and field(mat, 'baseColorMap') ~= '' and field(mat, 'opacityMap') ~= ''
      if pbr then
        set(mat, 'baseColorMap', ART .. 'roads/es_road_' .. name .. '_b.color.png')
        set(mat, 'baseColorFactor', '1 1 1 1', '1 1 1 1')
        if look.flat then set(mat, 'normalMapStrength', '0.3', '1') end
      elseif mat and field(mat, 'colorMap') ~= '' then -- picture and shape in one file, so it can only be tinted
        set(mat, 'diffuseColor', string.format('%.2f %.2f %.2f 1', unpack(look.tint)), '1 1 1 1')
      end
      if pbr or mat and field(mat, 'colorMap') ~= '' then
        mat:flush()
        mat:reload()
        counts.decals = counts.decals + 1
      end
    end
  end
end

local function restoreDecalRoads()
  local mats = {}
  for i = #roadDirt, 1, -1 do
    local d = roadDirt[i]
    local mat = scenetree.findObjectById(d.id)
    if mat then
      mat:setField(d.field, 0, d.value)
      mats[d.id] = mat
    end
  end
  for _, mat in pairs(mats) do
    mat:flush()
    mat:reload()
  end
  roadDirt, counts.decals = {}, 0
end

local terrain = {}

function terrain.key()
  return settings.terrain and ('rocks=' .. tostring(settings.rocks) .. ' beaches=' .. tostring(settings.beaches) .. ' roads=' .. settings.roads .. ' season=' .. settings.season)
end

function terrain.apply()
  local road = ROAD_LOOKS[settings.roads]
  local first = {} -- texture set and look -> the largest material with it
  local names = { roads = {}, alone = {} }
  local sandStays = false
  counts.terrain, counts.roads = 0, 0
  for _, layer in ipairs(terrainLayers()) do
    local name = isAutumn() and AUTUMN_LOOKS[layer.kind] or layer.kind or layer.road and road
    local done
    if name then
      local key = layer.set .. ' ' .. name
      local model = layer.kind ~= 'moss' and first[key]
      if layer.set == '' then
        done = paintClassic(layer, name)
      elseif model and model.square == layer.square then
        done = copyLook(model, layer)
      else
        done = paintPbr(layer, name)
        if done then first[key] = layer end
      end
    end
    if done then
      setGrip(layer, LOOKS[name].grip)
      painted[#painted + 1] = layer
      local what = layer.road and 'roads' or 'terrain'
      counts[what] = counts[what] + 1
    end
    if not done and layer.name:lower():find('beach', 1, true) then sandStays = true end
    if layer.road and done then table.insert(names.roads, layer.name)
    elseif not done and layer.name ~= '' then table.insert(names.alone, layer.name) end
  end
  grounds = { roads = table.concat(names.roads, ', '), alone = table.concat(names.alone, ', ') }
  readAgain(painted)
  if road then paintDecalRoads(road, sandStays) end
end

function terrain.revert()
  for i = #saved, 1, -1 do
    local s = saved[i]
    local mat = scenetree.findObjectById(s.id)
    if mat then mat:setField(s.field, 0, s.value) end
    if s.field == 'groundmodelName' then newGrip = true end
  end
  terrainQueue = {}
  readAgain(painted) -- shows after the next updateTerrain()
  saved, painted = {}, {}
  counts.terrain, counts.roads, grounds = 0, 0, { roads = '', alone = '' }
  restoreDecalRoads()
end

-- grass ---------------------------------------------------------------------------------------

local grass = {}

function grass.key()
  return settings.grass > 0 and table.concat({ settings.season, settings.grass, tostring(settings.flowers),
    tostring(settings.beaches), tostring(settings.rocks) }, ' ')
end

-- The plants of LEAFY as { material, tilt, types }, or nil when the game has no Jungle Rock Island
local function readLeafy()
  local text = readFile(JUNGLE_LEVEL .. 'main/MissionGroup/Level_objects/vegetation/items.level.json')
  if type(text) ~= 'string' then return nil end
  local defs = {}
  for line in text:gmatch('[^\r\n]+') do -- one object per line
    if line:find('"GroundCover"', 1, true) then
      local ok, def = pcall(jsonDecode, line)
      if ok and type(def) == 'table' and def.name then defs[def.name] = def end
    end
  end
  local function number(value, default) return type(value) == 'number' and value or default end
  local out = { types = {} }
  for _, want in ipairs(LEAFY) do
    local def = defs[want.name]
    if def and def.material and (not out.material or out.material == def.material) then
      out.material = def.material
      out.tilt = number(def.maxBillboardTiltAngle, 60)
      for _, t in ipairs(type(def.Types) == 'table' and def.Types or {}) do
        local uv = t.billboardUVs
        if type(uv) == 'table' and uv[4] and type(t.layer) == 'string' and t.layer ~= '' and #out.types < 8 then
          local min = number(t.sizeMin, 0.4)
          out.types[#out.types + 1] = { uv = table.concat(uv, ' '), p = number(t.probability, 1) * want.share,
            min = min, max = math.max(min, number(t.sizeMax, 1)),
            clump = number(t.maxClumpCount, 1), radius = number(t.clumpRadius, 1) }
        end
      end
    end
  end
  return #out.types > 0 and out or nil
end

-- One GroundCover. types: { layer, uv, p, min, max, clump, radius }, at most 8
local function growCover(material, types, amount, tilt)
  local level = COVER_LEVELS[settings.grass]
  local name = COVER_PREFIX .. (#covers + 1)
  local old = scenetree.findObject(name)
  if old then old:delete() end

  local cover = createObject('GroundCover')
  local function set(key, i, value) cover:setField(key, i, tostring(value)) end
  set('material', 0, material)
  set('radius', 0, level.radius)
  set('dissolveRadius', 0, level.radius * 0.7)
  set('gridSize', 0, 8)
  set('maxElements', 0, math.floor(level.maxElements * amount))
  set('maxBillboardTiltAngle', 0, tilt)
  set('reflectScale', 0, 0)
  set('useNewPlacementGpu', 0, 0) -- the GPU way can work from an old copy of the terrain
  set('zOffset', 0, -0.02)
  set('seed', 0, 100 + #covers)
  set('windGustLength', 0, 20)
  set('windGustFrequency', 0, 0.15)
  set('windGustStrength', 0, 0.12)
  set('windTurbulenceFrequency', 0, 1.2)
  set('windTurbulenceStrength', 0, 0.04)
  for i, t in ipairs(types) do
    local slot = i - 1
    set('billboardUVs', slot, t.uv)
    set('layer', slot, t.layer)
    set('probability', slot, t.p)
    set('sizeMin', slot, t.min)
    set('sizeMax', slot, t.max)
    set('sizeExponent', slot, 1)
    set('windScale', slot, 1)
    set('maxSlope', slot, 50)
    set('minElevation', slot, -99999)
    set('maxElevation', slot, 99999)
    set('minClumpCount', slot, 1)
    set('maxClumpCount', slot, t.clump)
    set('clumpExponent', slot, 1)
    set('clumpRadius', slot, t.radius)
  end
  cover.canSave = false
  cover:registerObject(name)
  covers[#covers + 1] = name
  if scenetree.MissionGroup then scenetree.MissionGroup:addObject(cover) end
  pcall(function() cover:postApply() end)
end

-- What grows on the ground: { material, types, tilt, flowers, flowerMaterial, share of flowers }
local function summerPlants()
  if not scenetree.findObject(GRASS_MATERIAL) then
    loadJsonMaterialsFile(ART .. 'grass/main.materials.json')
  end
  if leafy == nil then
    leafy = readLeafy() or false
    if leafy then
      for _, file in ipairs(FS:findFiles(JUNGLE_LEVEL .. 'art/shapes/groundcover/', '*materials.json', -1, true, false)) do
        loadJsonMaterialsFile(file)
      end
      if not scenetree.findObject(leafy.material) then leafy = false end
    end
    if not leafy then log('W', TAG, 'no ground plants from Jungle Rock Island, using plain grass') end
  end
  return { material = leafy and leafy.material or GRASS_MATERIAL, types = leafy and leafy.types or OWN_GRASS, tilt = leafy and leafy.tilt or 60,
    flowerMaterial = GRASS_MATERIAL, flowers = OWN_FLOWERS, share = 0.05 }
end

local function autumnPlants()
  if not scenetree.findObject(AUTUMN_MATERIAL) then
    loadJsonMaterialsFile(ART .. 'autumn/main.materials.json')
  end
  return { material = AUTUMN_MATERIAL, types = AUTUMN_PLANTS, tilt = 60, flowerMaterial = AUTUMN_MATERIAL, flowers = AUTUMN_FLOWERS, share = 0.03 }
end

function grass.apply()
  local grow = isAutumn() and autumnPlants() or summerPlants()
  local layers = {}
  for _, kind in ipairs({ 'lush', 'moss' }) do -- ground before rocks, large before small
    for _, layer in ipairs(terrainLayers()) do
      if layer.kind == kind and layer.name ~= '' then
        if #layers < MAX_LAYERS then layers[#layers + 1] = layer
        else log('I', TAG, 'no ground plants on "' .. layer.name .. '": limit of ' .. MAX_LAYERS .. ' layers') end
      end
    end
  end
  local function on(layer, types, list)
    for _, t in ipairs(types) do
      local copy = { layer = layer.name }
      for k, v in pairs(t) do copy[k] = v end
      list[#list + 1] = copy
    end
    return list
  end
  local flowers = {}
  for _, layer in ipairs(layers) do
    growCover(grow.material, on(layer, grow.types, {}), layer.kind == 'moss' and 0.5 or 1, grow.tilt)
    on(layer, grow.flowers, flowers)
  end
  -- one object for all flowers: a plant whose ground does not match is dropped, so the count grows with the layers
  if settings.flowers and #layers > 0 then growCover(grow.flowerMaterial, flowers, grow.share * #layers, 60) end
  counts.grass = #layers
end

function grass.revert()
  for _, name in ipairs(covers) do
    local obj = scenetree.findObject(name)
    if obj then obj:delete() end
  end
  covers = {}
  counts.grass = 0
end

-- plants --------------------------------------------------------------------------------------

local PLANTS = { 'grass', 'bush', 'shrub', 'leaf', 'leaves', 'foliage', 'plant', 'tree', 'fern', 'weed', 'hedge',
  'groundcover', 'vegetation', 'sage', 'reed', 'crop', 'wheat', 'branch', 'needles' }
local DRY = { 'dry', 'dead', 'desert', 'brown', 'autumn', 'fall', 'utah', 'sage', 'wheat', 'tumble', 'winter' }

local EVERGREEN = { 'pine', 'spruce', 'conifer', 'juniper', 'douglas', 'redwood', 'sequoia', 'hemlock', 'cypress', 'cedar',
  'needle', 'palm', 'tropical', 'cactus', 'yucca', 'agave', 'ivy' }

-- Tint for a plant material, green or for autumn golden, or nil to leave it alone. `text` is its name and texture path.
function M.plantTint(text, alphaTest, golden)
  text = text:lower()
  if not alphaTest or text:find('vehicles/', 1, true) or text:find(TAG:lower(), 1, true) then return nil end
  if text:find('jungle_rock_island', 1, true) then return nil end -- green already, and our palms come from there
  -- the level's own folder name says nothing about one material, and a street is not a tree
  local path = text:gsub('levels/[^/]+/', ''):gsub('street', '')
  if not hasAny(path, PLANTS) then return nil end
  if golden then
    if hasAny(path, EVERGREEN) then return nil end
    return hasAny(text, DRY) and { 1.25, 1.0, 0.55 } or { 2.2, 1.25, 0.4 }
  end
  if hasAny(text, DRY) then return { 0.60, 1.0, 0.48 } end
  return { 0.86, 1.0, 0.76 }
end

local function flushPlants(limit)
  for _ = 1, math.min(limit, #plantQueue) do
    local job = table.remove(plantQueue)
    local mat = scenetree.findObjectById(job.id)
    if mat then
      mat:setField(job.field, 0, job.value)
      mat:flush()
      mat:reload()
    end
  end
end

local greenery = {}

function greenery.key() return settings.plants and 'season ' .. settings.season end

function greenery.apply()
  flushPlants(math.huge) -- a revert may still be waiting, its values must be back before they are read again
  for _, mat in ipairs(objectsOf('Material')) do
    local pbr = (tonumber(field(mat, 'version')) or 1) >= 1.5
    local text = (mat:getName() or '') .. ' ' .. field(mat, pbr and 'baseColorMap' or 'colorMap')
    local alphaTest = field(mat, 'alphaTest')
    local tint = not autumn.ours[mat:getName() or ''] and M.plantTint(text, alphaTest == '1' or alphaTest == 'true', isAutumn())
    if tint then
      local name = pbr and 'baseColorFactor' or 'diffuseColor'
      local before = field(mat, name)
      local r, g, b, a = before:match('(%S+)%s+(%S+)%s+(%S+)%s*(%S*)')
      r, g, b, a = tonumber(r) or 1, tonumber(g) or 1, tonumber(b) or 1, tonumber(a) or 1
      local id = mat:getId()
      plants[id] = { field = name, value = before ~= '' and before or '1 1 1 1' }
      plantQueue[#plantQueue + 1] = { id = id, field = name,
        value = string.format('%.4f %.4f %.4f %.4f', r * tint[1], g * tint[2], b * tint[3], a) }
    end
  end
  counts.plants = #plantQueue
end

function greenery.revert(leaving)
  plantQueue = {}
  for id, p in pairs(plants) do
    if leaving then
      local mat = scenetree.findObjectById(id)
      if mat then mat:setField(p.field, 0, p.value) end
    end
    plantQueue[#plantQueue + 1] = { id = id, field = p.field, value = p.value }
  end
  plants = {}
  counts.plants = 0
end

-- sky -----------------------------------------------------------------------------------------

-- What a season makes of each value, by the names of the game's getters and setters
local ENV = {
  { get = 'getCloudCover', set = 'setCloudCover', summer = function(v) return math.min(v, 0.15) end,
    autumn = function(v) return math.max(0.3, math.min(v, 0.42)) end },
  { get = 'getFogDensity', set = 'setFogDensity', summer = function(v) return v * 0.5 end,
    autumn = function(v) return math.max(v, 0.00045) end },  -- haze over the far hills, one sees some 8 km
  { get = 'getCloudCirrusCoverage', set = 'setCloudCirrusCoverage', autumn = function(v) return math.max(v, 0.5) end },
  { get = 'getCloudCirrusDensity', set = 'setCloudCirrusDensity', autumn = function(v) return math.max(v, 0.4) end },
}
local GOLDEN_HOUR = 0.195  -- 0 is noon, 0.245 sunset

-- The getters return more than one value in some game versions, so only the first may reach tonumber
local function read(e)
  local get = core_environment[e.get]
  if not get then return nil end
  local value = get()
  return tonumber(value)
end

local function timeOfDay()
  local tod = core_environment.getTimeOfDay()
  return tod and tonumber(tod.time)
end

-- 0.7 of the way from noon to sunset is afternoon and 0.94 evening, wherever and whenever the map is
local function goldenHour()
  local ok, from, to = pcall(function()
    return core_environment.getSolarTimeOfDayValue('afternoon'), core_environment.getSolarTimeOfDayValue('evening')
  end)
  from, to = ok and tonumber(from), ok and tonumber(to)
  return from and to and from < to and from + (to - from) * 0.4 or GOLDEN_HOUR
end

local sky = {}

function sky.key() return settings.sky and 'season ' .. settings.season end

function sky.apply()
  for i, e in ipairs(ENV) do
    local change = e[isAutumn() and 'autumn' or 'summer']
    local before = change and read(e)
    if before then
      core_environment[e.set](change(before))
      env[i] = { before = before, set = read(e) or change(before) }
    end
  end
  local time = isAutumn() and timeOfDay()
  if time and (time < 0.25 or time > 0.75) then -- the night stays night
    core_environment.setTimeOfDay({ time = goldenHour() })
    env.time = { before = time, set = timeOfDay() }
  end
end

function sky.revert()
  -- a value the player changed in the meantime stays theirs
  local function untouched(now, was) return now and math.abs(now - was.set) <= math.abs(was.set) * 0.01 + 1e-7 end
  for i, e in ipairs(ENV) do
    local was = env[i]
    if was and untouched(read(e), was) then core_environment[e.set](was.before) end
  end
  if env.time and untouched(timeOfDay(), env.time) then core_environment.setTimeOfDay({ time = env.time.before }) end
  env = {}
end

-- water ---------------------------------------------------------------------------------------

local waters = {}

function waters.key() return settings.water > 0 and settings.water end
function waters.apply() water.apply(settings.water) end
function waters.revert() water.revert() end

-- jungle --------------------------------------------------------------------------------------

local trees = {}

function trees.key() return settings.jungle > 0 and settings.swapTrees and 'out' end
function trees.apply() jungle.takeOld() end
function trees.revert() jungle.putBack() end

local palms = {}

function palms.key()
  return settings.jungle > 0 and table.concat({ settings.season, settings.jungle, tostring(settings.swapTrees),
    tostring(settings.beaches), tostring(settings.rocks) }, ' ')
end

-- The green materials of the map's main terrain block: material index -> 'lush' or 'moss'
local function greenGround()
  local kinds = {}
  local block = core_terrain.getTerrain()
  local id = block and block:getId()
  for _, layer in ipairs(terrainLayers()) do
    for _, slot in ipairs(layer.slots) do
      if slot[1] == id then kinds[slot[2]] = layer.kind end
    end
  end
  return kinds
end

function palms.apply()
  local chances = {}
  for i, kind in pairs(greenGround()) do chances[i] = kind == 'moss' and 0.4 or 1 end
  jungle.grow({ level = settings.jungle, autumn = isAutumn(), kinds = chances })
end

function palms.revert() jungle.clear() end

-- tyre tracks ---------------------------------------------------------------------------------

local marks = {}

function marks.key()
  return settings.tracks and settings.terrain and (tostring(settings.beaches) .. ' ' .. tostring(settings.rocks))
end
function marks.apply() tracks.start(greenGround()) end
function marks.revert() tracks.stop() end

-- falling leaves ------------------------------------------------------------------------------

local falling = {}

function falling.key() return isAutumn() and settings.leaves and 'on' end
function falling.apply() leaves.start() end
function falling.revert() leaves.stop() end

-- control -------------------------------------------------------------------------------------

-- the bridge ------------------------------------------------------------------------------------

local span = {}

-- The spot on this map where the player stood when he chose the bridge, { x, y, z }, or nil
local function bridgeSpot()
  local at = settings.bridges[getMissionFilename()]
  return type(at) == 'table' and tonumber(at[1]) and tonumber(at[2]) and tonumber(at[3]) and at or nil
end

-- The bridge under the player's car becomes the one that gets the look. Is there one, here or from before?
local function chooseBridge()
  local car = be:getPlayerVehicle(0)
  local p = car and car:getPosition()
  if p and not (bridgeSpot() and bridge.isOn(p.x, p.y, p.z)) and bridge.isBridge(p.x, p.y, p.z) then
    settings.bridges[getMissionFilename()] = { p.x, p.y, p.z }
  end
  return bridgeSpot() ~= nil
end

function span.key()
  local at = bridgeSpot()
  return settings.bridge > 0 and at and string.format('%d %.2f %.2f %.2f', settings.bridge, at[1], at[2], at[3])
end
function span.apply() bridge.start(bridgeSpot(), settings.bridge) end
function span.revert(leaving) bridge.stop(leaving) end

-- the jump --------------------------------------------------------------------------------------

local leap = {}

-- Where the player stood on this map and which way he looked, { x, y, z, tx, ty }, or nil
local function jumpSpot()
  local at = settings.jumps[getMissionFilename()]
  if type(at) ~= 'table' then return nil end
  for i = 1, 5 do if not tonumber(at[i]) then return nil end end
  return at
end

function leap.key()
  local at = jumpSpot()
  return settings.jump > 0 and at and string.format('%d %d %s %.2f %.2f %.2f %.4f %.4f', settings.jump, settings.jumpCount, tostring(settings.ring), at[1], at[2], at[3], at[4], at[5])
end
function leap.apply() jump.start(jumpSpot(), settings.jump, settings.jumpCount, settings.ring) end
function leap.revert(leaving) jump.stop(leaving) end

-- the closed road ------------------------------------------------------------------------------

local block = {}

-- Where the car stood on this map, which way it looked and half its length, { x, y, z, tx, ty, half }, or nil
local function closedSpot()
  local at = settings.closures[getMissionFilename()]
  if type(at) ~= 'table' then return nil end
  for i = 1, 6 do if not tonumber(at[i]) then return nil end end
  return at
end

function block.key()
  local at = closedSpot()
  -- with another bridge below it, it is measured again
  return settings.closed and at and string.format('%.2f %.2f %.2f %.4f %.4f %.2f ', unpack(at)) .. tostring(span.key())
end
function block.apply() closed.start(closedSpot()) end
function block.revert(leaving) closed.stop(leaving) end

-- In the order they are switched on. settings: a click on one of them gives a blocked part another try.
-- autumn: its label in autumn
local PARTS = {
  { name = 'terrain', part = terrain, label = 'Green ground', autumn = 'Golden ground', settings = { terrain = true, rocks = true, beaches = true, roads = true } },
  { name = 'sky', part = sky, label = 'Sky', settings = { sky = true } },
  { name = 'water', part = waters, label = 'Water', settings = { water = true } },
  { name = 'bridge', part = span, label = 'Bridge', settings = { bridge = true } }, -- before the trees, so none grows into a tower
  { name = 'closed', part = block, label = 'Closed road', settings = { closed = true, bridge = true } }, -- after the bridge it stands on
  { name = 'jump', part = leap, label = 'Jump', settings = { jump = true, jumpCount = true, ring = true } }, -- the same
  { name = 'grass', part = grass, label = 'Ground plants', settings = { grass = true, flowers = true } },
  { name = 'trees', part = trees, label = 'Old trees out', settings = { swapTrees = true, jungle = true } },
  { name = 'jungle', part = palms, label = 'Palms', autumn = 'Autumn trees', settings = { swapTrees = true, jungle = true } },
  { name = 'plants', part = greenery, label = 'Green bushes', autumn = 'Golden bushes', settings = { plants = true } },
  { name = 'tracks', part = marks, label = 'Tyre tracks', settings = { tracks = true, terrain = true } },
  { name = 'leaves', part = falling, label = 'Falling leaves', settings = { leaves = true } },
}
local function labelOf(p) return isAutumn() and p.autumn or p.label end

local function attempt(what, fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then
    lastError = what .. ': ' .. tostring(err)
    log('E', TAG, lastError)
  end
  return ok
end

local function sendState()
  counts.jungle, counts.oldTrees, counts.water = jungle.planted, jungle.taken, water.count
  local state = { version = VERSION, counts = counts, error = lastError, hidden = hidden, grounds = grounds, level = levelLoaded(), steps = steps,
    needsReload = needsReload, left = jungle.left, busy = change and (change.part and labelOf(change.part) or 'FPS') or nil, green = autumn.green,
    bridgeInfo = bridge.info, bridgeProblem = bridge.problem, jumpInfo = jump.info, jumpProblem = jump.problem, jumpBusy = jump.busy, jumpPlace = levelLoaded() and jumpSpot() ~= nil,
    closedInfo = closed.info, closedProblem = closed.problem, closedBusy = closed.busy, closedPlace = levelLoaded() and closedSpot() ~= nil,
    placed = { count = placed.count, restored = placed.restored, problem = placed.problem } }
  for key in pairs(DEFAULTS) do state[key] = settings[key] end
  guihooks.trigger('EndlessSummerState', state)
end

local function switchOff(p)
  if active[p.name] then attempt(p.name .. ' off', p.part.revert) end
  active[p.name] = nil
end

local function restartMeter()
  change.skip, change.time, change.frames = MEASURE_SKIP, 0, {}
  change.slow, change.slowTime = 0, 0
end

-- Brings every part to what the settings ask for. Only parts whose settings changed are touched.
-- What has to go goes at once, what has to come is left to nextPart().
local function sync()
  if not levelLoaded() then return end
  lastError = nil
  local todo, off = {}, false
  for _, p in ipairs(PARTS) do
    local want = settings.enabled and p.part.key() or nil
    if want and blocked[p.name] == want then want = nil end
    if active[p.name] ~= want then
      if want then
        todo[#todo + 1] = p
      else
        switchOff(p)
        off = true
      end
    end
  end
  attempt('terrain', updateTerrain)
  if #todo == 0 and not off then
    if change then change.todo = {} end -- what was still to come is not wanted any more
    return
  end
  local last = change
  change = { todo = todo, label = settings.enabled and 'Before' or isAutumn() and 'Autumn off' or 'Summer off' }
  if last and last.part and active[last.part.name] then
    change.part, change.fps = last.part, last.fps -- not measured yet
  else
    steps, needsReload = {}, false
    if not settings.enabled then change.fps = normalFps end
  end
  restartMeter()
end

local function note(label, fps, off)
  local ok, wait = pcall(function() return VariableRegistry.get('$fps::waitForGPU', -1) end)
  wait = ok and tonumber(wait) or -1
  for i = #steps, 1, -1 do
    if steps[i].label == label and label ~= 'Without it' then table.remove(steps, i) end -- measured again after quick clicks
  end
  steps[#steps + 1] = { label = label, fps = math.floor(fps + 0.5), wait = wait >= 15 and math.floor(wait + 0.5) or nil, off = off or false }
  log('I', TAG, string.format('%s: %.1f FPS, %.1f ms waiting for the graphics card, video memory %s%s',
    label, fps, wait, videoMemory(), off and ', too slow, switched off' or ''))
end

local function nextPart()
  local p = table.remove(change.todo, 1)
  change.part = p
  if p then
    switchOff(p) -- its older look, when only a setting changed
    if p.name == 'bridge' then -- the bridge is measured with nothing standing on it
      for _, other in ipairs(PARTS) do if other.name == 'closed' then switchOff(other) end end
    end
    -- marked active even when it fails half way, so switching off still cleans up
    active[p.name] = p.part.key()
    attempt(p.name, p.part.apply)
    attempt('terrain', updateTerrain)
    restartMeter()
  else
    log('I', TAG, string.format('%s: %d terrain materials, %d grass layers, %d plant materials, %d palms and bushes, %d old trees out',
      settings.enabled and 'on' or 'off', counts.terrain + counts.roads, counts.grass, counts.plants, jungle.planted, jungle.taken))
    change = nil
  end
  sendState()
end

-- Is this frame rate so bad that the last part has to go?
local function ruined(fps)
  return change.part and settings.guard and change.fps and fps < BAD_FPS and fps < BAD_SHARE * change.fps
end

local function giveUp(fps)
  note(labelOf(change.part), fps, true)
  for _, p in ipairs(PARTS) do
    -- without the palms the old trees have to come back
    if p == change.part or (change.part.name == 'jungle' and p.name == 'trees') then
      blocked[p.name] = active[p.name]
      switchOff(p)
    end
  end
  attempt('terrain', updateTerrain)
  change.part, change.label = nil, 'Without it'
  restartMeter()
  sendState()
end

-- One frame of a change: `took` seconds long, `working` while a part still loads or plants, `loading` when it was
-- long because of a new shape
local function step(took, working, loading)
  if working then
    if loading then return end
    local slow = took > 0.1
    change.slow, change.slowTime = slow and change.slow + 1 or 0, slow and change.slowTime + took or 0
    -- a single long frame is loading, many in a row are not
    if change.slow >= 5 and change.slowTime > 4 and ruined(change.slow / change.slowTime) then
      giveUp(change.slow / change.slowTime)
    end
    return
  end
  if change.skip > 0 then
    change.skip = change.skip - took
    return
  end
  table.insert(change.frames, took)
  change.time = change.time + took
  if change.time < MEASURE_TIME then return end
  table.sort(change.frames)
  local fps = 1 / math.max(0.001, change.frames[math.ceil(#change.frames / 2)])
  if ruined(fps) then return giveUp(fps) end
  note(change.part and labelOf(change.part) or change.label, fps)
  if not change.part and change.fps and fps < BAD_FPS and fps < BAD_SHARE * change.fps then needsReload = true end
  if not next(active) and change.label == 'Before' then normalFps = fps end
  change.fps = fps
  nextPart()
end

-- `leaving`: the level or the extension goes away, so values go back at once. What the screen shows follows later.
local function revertAll(leaving)
  change = nil
  for i = #PARTS, 1, -1 do
    local p = PARTS[i]
    if active[p.name] then attempt(p.name .. ' off', p.part.revert, leaving) end
    active[p.name] = nil
  end
  if leaving then jungle.leave() end -- it may still be putting the old trees back
  startTimer = nil
  sendState()
end

local HIGHEST = { grass = 3, jungle = 3, roads = 3, water = 4, season = 2, bridge = 8, jump = 2, jumpCount = 12, slow = 3, slowTime = 15 }
local LOWEST = { season = 1, jumpCount = 1, slowTime = 1 }
local function clampLevel(key, value) return math.max(LOWEST[key] or 0, math.min(HIGHEST[key], math.floor(value))) end

local function loadSettings()
  local file = jsonReadFile(SETTINGS_FILE) or {}
  if file.version ~= SETTINGS_VERSION then file = {} end
  if not file.designs and file.bridge and file.bridge > 1 then file.bridge = 3 end -- before 1.5: 2 white, 3 blue. Now 3 is the white one. The numbers of 1.5 still fit: 2 racing, 4 stone
  settings.version, settings.designs = SETTINGS_VERSION, true
  for key, default in pairs(DEFAULTS) do
    local value = file[key]
    if type(value) ~= type(default) then value = default end
    settings[key] = value
  end
  for key in pairs(HIGHEST) do settings[key] = clampLevel(key, settings[key]) end
  settings.bridges = type(file.bridges) == 'table' and file.bridges or {} -- level -> spot on its bridge
  settings.closures = type(file.closures) == 'table' and file.closures or {} -- level -> spot and way of the car in front of the closed road
  settings.jumps = type(file.jumps) == 'table' and file.jumps or {} -- level -> spot and way of its jump
end

function M.set(key, value)
  if DEFAULTS[key] == nil or type(value) ~= type(DEFAULTS[key]) then
    log('E', TAG, 'unknown setting or wrong type: ' .. tostring(key))
    return
  end
  if HIGHEST[key] then value = clampLevel(key, value) end
  if key == 'bridge' and value > 0 and levelLoaded() and not chooseBridge() then
    bridge.problem = bridge.NONE
    return sendState()
  end
  settings[key] = value
  for _, p in ipairs(PARTS) do
    if p.settings[key] or key == 'enabled' or key == 'guard' or key == 'season' then blocked[p.name] = nil end
  end
  jsonWriteFile(SETTINGS_FILE, settings, true)
  startTimer = nil
  sync()
  sendState()
end

-- The button "Build it here": the start is where the car stands, its nose shows the way
function M.jumpHere()
  local car = levelLoaded() and be:getPlayerVehicle(0)
  if not car then
    jump.problem = jump.NONE
    return sendState()
  end
  local p, d = car:getPosition(), car:getDirectionVector()
  local l = math.sqrt(d.x * d.x + d.y * d.y)
  if jump.busy or l < 0.1 then return end
  if jump.isOn(p) then -- the car would fall
    jump.problem = jump.HERE
    return sendState()
  end
  settings.jumps[getMissionFilename()] = { p.x, p.y, p.z, d.x / l, d.y / l }
  for _, part in ipairs(PARTS) do
    if part.name == 'jump' then switchOff(part) end -- also the same place gets another try
  end
  M.set('jump', math.max(1, settings.jump))
end

-- The button "Close the road behind me"
function M.closeHere()
  local car = levelLoaded() and be:getPlayerVehicle(0)
  if not car then
    closed.problem = closed.NONE
    return sendState()
  end
  local p, d = car:getPosition(), car:getDirectionVector()
  local l = math.sqrt(d.x * d.x + d.y * d.y)
  if closed.busy or l < 0.1 then return end
  local ok, long = pcall(function() return car:getInitialLength() end)
  local half = math.max(1.5, math.min(6, (ok and tonumber(long) or 4.8) / 2))
  -- the place of a car is not always its middle
  local fine, x, y = pcall(function() return car:getSpawnWorldOOBBCenterXYZ() end)
  if not fine or not x or (x - p.x) ^ 2 + (y - p.y) ^ 2 > 16 then x, y = p.x, p.y end
  settings.closures[getMissionFilename()] = { x, y, p.z, d.x / l, d.y / l, half }
  for _, part in ipairs(PARTS) do
    if part.name == 'closed' then switchOff(part) end -- also the same place gets another try
  end
  M.set('closed', true)
end

-- The button "Car to the start"
function M.jumpStart() attempt('jump', jump.toStart) end

-- From the car at the START of the jump: it is broken
function M.repair(id)
  local car = be:getPlayerVehicle(0)
  if car and car:getId() == id and active.jump and settings.mend then attempt('repair', jump.repair, car) end
end

-- The button "Forget them": the bridges placed on this map are not put back any more
function M.forget()
  attempt('placed bridges', placed.forget)
  sendState()
end

function M.toggle()
  M.set('enabled', not settings.enabled)
  ui_message('Endless Summer: ' .. (settings.enabled and 'ON' or 'OFF'), 3, TAG)
end

function M.noon()
  local tod = core_environment.getTimeOfDay()
  if tod then
    tod.time = 0.02 -- 0 is noon, 0.5 is midnight
    core_environment.setTimeOfDay(tod)
  end
end

-- Numpad 5: takes the panel off the screen, or brings it back. Not kept in the settings: after the next start of the game it is there again.
function M.panel()
  hidden = not hidden
  guihooks.trigger('EndlessSummerPanel', { hidden = hidden })
end

-- The game moves its camera with numpad 5. Our key has an action map of its own, which has to be asked before the game's maps, else both
-- would answer. The game makes the map when it reads the keys, so it can be missing at first.
local listening, listenWait = false, 0
local function keyMap() return scenetree.findObject('EndlessSummerActionMap') end
local function listen(dt)
  listenWait = listenWait - dt
  if listenWait > 0 then return end
  listenWait = 1
  local map = keyMap()
  if map then
    map:pushFirst()
    listening = true
  end
end
local function stopListening()
  local map = listening and keyMap()
  if map then map:pop() end
  listening = false
end

-- For bug reports: writes what the mod sees on this map to the console and beamng.log
function M.report()
  log('I', TAG, 'version ' .. VERSION .. ', ' .. (isAutumn() and 'autumn' or 'summer') .. ', trees without autumn colours: ' .. autumn.green)
  for _, layer in ipairs(terrainLayers()) do
    local set = layer.set ~= '' and scenetree.findObject(layer.set)
    log('I', TAG, string.format('terrain "%s" groundmodel "%s" -> %s%s, set "%s" base %s macro %s detail %s, now %s', layer.name,
      field(layer.mat, 'groundmodelName'), layer.kind or layer.road and 'dirt road' or 'unchanged', string.format(' (%.0f %% under roads)', (survey.share[layer.name] or 0) * 100), layer.set,
      set and field(set, 'baseTexSize') or '-', set and field(set, 'macroTexSize') or '-', set and field(set, 'detailTexSize') or '-',
      field(layer.mat, layer.set ~= '' and 'baseColorBaseTex' or 'diffuseMap')))
  end
  log('I', TAG, 'ground plants: ' .. (isAutumn() and AUTUMN_MATERIAL or leafy and leafy.material or 'own grass') .. ', jungle: ' .. jungle.planted .. ', old trees taken out: ' .. jungle.taken .. ', tyre tracks: ' .. tracks.prints .. ' prints, ' .. tracks.roads .. ' roads')
  for _, class in ipairs({ 'River', 'WaterBlock', 'WaterPlane' }) do log('I', TAG, class .. ': ' .. #objectsOf(class)) end
  log('I', TAG, 'water with a summer colour: ' .. water.count)
  local at, info = bridgeSpot(), bridge.info
  log('I', TAG, 'bridge: ' .. (at and string.format('chosen at %.1f %.1f %.1f, ', at[1], at[2], at[3]) or 'none chosen, ')
    .. (info and string.format('design %d, %d m, %d arches, %d lamps', settings.bridge, info.length, info.arches, info.lamps) or bridge.problem or 'as it is'))
  local j = jump.info
  log('I', TAG, 'jump: ' .. (j and string.format('%d x kind %d, gap %d m, %d km/h, run-up %d m, %d m above the ground, then %d m of hard ground, %d m down, best %s', settings.jumpCount, settings.jump, j.gap, j.speed, j.run, j.high, j.long, j.down, tostring(j.best))
    or jump.problem or jumpSpot() and 'a place is chosen' or 'none'))
  log('I', TAG, 'closed road: ' .. (closed.info and string.format('%d m behind the car', closed.info.long) or closed.problem or closedSpot() and 'a place is chosen' or 'none'))
  log('I', TAG, 'decal road materials with the look of the dirt roads: ' .. counts.decals)
  for _, t in ipairs(jungle.left) do log('I', TAG, 'still standing: ' .. t.count .. ' x ' .. t.name) end
  for _, st in ipairs(steps) do
    log('I', TAG, string.format('%s: %d FPS%s', st.label, st.fps, st.off and ', switched off' or ''))
  end
  log('I', TAG, 'video memory: ' .. videoMemory())
  log('I', TAG, 'last error: ' .. tostring(lastError))
end

M.requestState = sendState
M.wheelSizes = tracks.wheelSizes -- the car answers here

-- hooks ---------------------------------------------------------------------------------------

local function scheduleStart()
  if settings.enabled and not next(active) then startTimer = START_DELAY end
end

local trackMeter = { time = 0, frames = 0, wait = 0 } -- what the tyre tracks cost, for the panel

function M.onPreRender(dtReal)
  if not active.tracks then return end
  local from = clock()
  if not attempt('tyre tracks', tracks.update, dtReal) then
    attempt('tyre tracks off', tracks.stop) -- one error is enough, not one per frame
    active.tracks = nil
    return sendState()
  end
  local m = trackMeter
  m.time, m.frames, m.wait = m.time + clock() - from, m.frames + 1, m.wait - dtReal
  if m.wait <= 0 then
    local function ms(seconds) return seconds / m.frames * 1000 end
    guihooks.trigger('EndlessSummerTracks', { prints = tracks.prints, roads = tracks.roads, ms = ms(m.time), lay = ms(tracks.layTime), road = ms(tracks.roadTime) })
    tracks.layTime, tracks.roadTime = 0, 0
    trackMeter = { time = 0, frames = 0, wait = 2 }
  end
end

local keepBroken, jumpBroken, closedBroken = false, false, false

function M.onUpdate(dtReal)
  local now = clock()
  local took = lastFrame and now - lastFrame or 0
  lastFrame = now
  if not listening then listen(dtReal) end
  local working, loading = #plantQueue > 0 or bridge.busy or closed.busy or jump.busy or jungle.busy, jungle.loading
  if #plantQueue > 0 then
    attempt('plants', flushPlants, PLANTS_PER_FRAME)
  elseif bridge.busy then
    local err = bridge.update()
    if err then
      lastError = 'bridge: ' .. err
      log('E', TAG, lastError)
    end
  elseif closed.busy then
    local err = closed.update()
    if err then
      lastError = 'closed road: ' .. err
      log('E', TAG, lastError)
    end
  elseif jump.busy and not (jump.waiting and jungle.busy) then
    local err = jump.update()
    if err then
      lastError = 'jump: ' .. err
      log('E', TAG, lastError)
    end
  elseif jungle.busy then
    local err = jungle.update()
    if err then
      lastError = 'jungle: ' .. err
      log('E', TAG, lastError)
    end
  end
  if active.leaves and not attempt('falling leaves', leaves.update, dtReal) then
    switchOff(PARTS[#PARTS])
    sendState()
  end
  if active.bridge and not attempt('bridge lamps', bridge.shine, dtReal) then bridge.darken() end
  if active.jump and not jumpBroken then jumpBroken = not attempt('jump', jump.watch, dtReal, settings.slow, settings.slowTime, settings.mend) end
  if active.closed and not closedBroken then closedBroken = not attempt('closed road', closed.watch, dtReal) end
  if jump.changed or closed.changed then
    jump.changed, closed.changed = false, false
    sendState()
  end
  if settings.keep and not keepBroken and levelLoaded() then keepBroken = not attempt('placed bridges', placed.update, dtReal) end
  if placed.changed then
    placed.changed = false
    sendState()
  end
  if change then step(took, working, loading) end
  if startTimer then
    startTimer = startTimer - dtReal
    if startTimer <= 0 then
      startTimer = nil
      sync()
      sendState()
    end
  end
end

local function putBack()
  if settings.keep and levelLoaded() then attempt('placed bridges', placed.restore) end
end

function M.onExtensionLoaded()
  loadSettings()
  if levelLoaded() then
    putBack()
    scheduleStart()
  end
end

function M.onClientStartMission()
  putBack() -- first, one of them may be the bridge that gets a new design
  scheduleStart()
end
function M.onVehicleSpawned(id) water.onVehicleSpawned(scenetree.findObjectById(id)) end
function M.onVehicleResetted(id)
  local car = be:getPlayerVehicle(0)
  if car and car:getId() == id then jump.onVehicleReset(car) end
end
function M.onClientEndMission()
  revertAll(true)
  terrainQueue, plantQueue, newGrip = {}, {}, false
  survey, leafy, normalFps = nil, nil, nil -- the level's materials go with it
  jungle.onLevelEnd()
  bridge.onLevelEnd()
  jump.onLevelEnd()
  closed.onLevelEnd()
  jumpBroken, closedBroken = false, false
  placed.forgetLevel()
end
function M.onExtensionUnloaded()
  stopListening()
  revertAll(false)
  flushPlants(math.huge)
  updateTerrain()
  while jungle.busy do jungle.update() end
end

-- Lua reload (Ctrl+L): the originals would be lost with this module, so they go back first
function M.onSerialize()
  stopListening()
  revertAll(true)
  flushPlants(math.huge)
  updateTerrain()
  return {}
end

-- The world editor must never save our textures into the map
function M.onEditorBeforeSaveLevel()
  revertAll(true)
  if settings.keep then attempt('placed bridges', placed.refresh, true) end
end
function M.onEditorDeactivated()
  if settings.keep and levelLoaded() then attempt('placed bridges', placed.refresh, false) end
end
M.onEditorAfterSaveLevel = scheduleStart

return M
