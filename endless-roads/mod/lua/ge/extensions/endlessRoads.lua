-- Endless Roads: bridges, the big jump, a closed road, new surfaces for dirt roads, and five lands along the way that was driven.
--
-- Parts, each with key(), apply() and revert():
--   roads    dirt roads, painted on the terrain or laid as decal roads, become asphalt, gravel, concrete ... While a land stands, all
--            the ground of the map looks like it instead
--   bridge   one bridge, chosen by the player, gets a new design (endlessRoads/bridge.lua)
--   closed   the road behind the car is closed by a meteor, with start lines in front (endlessRoads/closed.lua)
--   jump     a run-up, a ramp, trains or lorries above lava and a wavy road at the place the player chose (endlessRoads/jump.lua)
--   scene    a land round a drive that was recorded, as red rocks or dunes (endlessRoads/scene.lua, land.lua)
-- Bridges the player put on a map with the World Editor are remembered (endlessRoads/placed.lua).
-- Everything is runtime only. Switching off puts the original values back.
-- The parts go on one after the other. The frame rate is measured after each, and a part that ruins it is
-- switched off again. The panel lists the numbers.
-- Nature and weather are another mod, Endless Summer. Each works without the other. Together this one goes first, see starting().

local util = require('ge/extensions/endlessRoads/util')
local bridge = require('ge/extensions/endlessRoads/bridge')
local closed = require('ge/extensions/endlessRoads/closed')
local forest = require('ge/extensions/endlessRoads/forest')
local jump = require('ge/extensions/endlessRoads/jump')
local placed = require('ge/extensions/endlessRoads/placed')
local scene = require('ge/extensions/endlessRoads/scene')
local alive = require('ge/extensions/endlessRoads/alive')
local meter = require('ge/extensions/endlessRoads/meter')
local grass = require('ge/extensions/endlessRoads/grass')
local field, hasAny, objectsOf = util.field, util.hasAny, util.objectsOf

local M = {}

local TAG = 'endlessRoads'
local SETTINGS_FILE = 'settings/endlessRoads.json'
local BEFORE = 'settings/endlessSummer.json' -- from the time when both were one mod, for the places the player chose then
local ART = '/art/endlessRoads/'
local VERSION = '2.1.3'         -- same as in ui/modules/apps/EndlessRoads/app.json
local MEASURE_SKIP = 0.6      -- seconds left out after a change, before the frame rate is measured
local MEASURE_TIME = 1        -- seconds of measuring
local BAD_FPS = 30            -- a part is switched off when it takes the game below this ...
local BAD_SHARE = 0.6         -- ... and below this share of the frame rate it had before
local START_DELAY = 3         -- seconds after a level start before the map is changed

local DEFAULTS = {
  enabled = true,
  roads = 0,        -- dirt roads: 0 as they are, else a number in ROAD_LOOKS
  bridge = 0,       -- the bridge the player chose: 0 as it is, else a number in DESIGNS of bridge.lua
  closed = false,   -- the closed road behind the place the player chose, and the start lines
  jump = 0,         -- the big jump at the place the player chose: 0 none, 1 over trains, 2 over lorries
  jumpCount = 6,    -- over how many
  track = 1,        -- its run-up: a number in TRACKS of jump.lua, 1 a race track, 2 plates of steel on a lattice
  slow = 2,         -- slow motion in the air: 0 none, 1 half the speed, 2 a quarter, 3 an eighth
  slowTime = 2,     -- for how many seconds from the take-off
  mend = true,      -- a broken car that comes to the START is repaired (endlessRoads/repair.lua)
  ring = false,     -- a ring of fire above them
  scene = 0,        -- round the drive that was recorded: 0 the map as it is, else a number in LANDS
  keep = true,      -- bridges the player placed are remembered and put back
  meadow = 1,       -- how far round the camera grass grows, that of the map and of Endless Summer: 0 as it is, else a number in REACHES of
                    -- grass.lua. Not called grass, that is a setting of Endless Summer in the file of BEFORE
  smoke = true,     -- above the lava, the meteor and the volcanoes
  guard = true,     -- switch off a part that ruins the frame rate
}

-- Pixel sizes the textures ship in. A terrain texture must have exactly the size its texture set asks for.
local BASE_SIZES = { [512] = true, [1024] = true, [2048] = true, [4096] = true, [8192] = true }
local FINE_SIZES = { [512] = true, [1024] = true, [2048] = true }

-- How a road looks and feels. The textures are es_<name>_b, and es_<name>_d and _nm for what one sees close up, `size` metres wide
-- (ROAD_LOOKS in tools/make_textures.py). `tint` is for roads that can only be coloured.
-- `flat` takes the ruts and lumps of the old ground out of the picture.
local LOOKS = {
  asphalt = { macro = '0.05 0.06', size = 3, strength = '1 0.3', grip = 'ASPHALT', flat = true, tint = { 0.5, 0.62, 0.82 } },
  gravel = { macro = '0.08 0.1', size = 4, strength = '1 0.3', grip = 'GRAVEL', tint = { 0.85, 1, 1.2 } },
  soil = { macro = '0.12 0.12', size = 6, strength = '1 0.3', tint = { 0.6, 0.57, 0.52 } },
  mountain = { macro = '0.08 0.08', size = 8, strength = '1 0.35', grip = 'ASPHALT_OLD', flat = true, tint = { 0.85, 1.05, 1.3 } },
  concrete = { macro = '0.05 0.06', size = 10, strength = '1 0.4', grip = 'ASPHALT', flat = true, tint = { 1.05, 1.25, 1.5 } },
  cobbles = { macro = '0.05 0.06', size = 3, strength = '1 0.3', grip = 'COBBLESTONE', flat = true, tint = { 0.8, 1, 1.3 } },
  -- the ground of the lands. The grip stays that of the map, so a drive stays what it was
  canyon = { macro = '0.06 0.06', size = 7, strength = '1 0.4', flat = true, tint = { 1.3, 0.9, 0.7 } },
  snow = { macro = '0.03 0.03', size = 9, strength = '1 0.4', flat = true, tint = { 1.6, 1.9, 2.4 } },
  volcano = { macro = '0.04 0.04', size = 7, strength = '1 0.4', flat = true, tint = { 0.25, 0.3, 0.4 } },
  dunes = { macro = '0.05 0.05', size = 7, strength = '1 0.4', flat = true, tint = { 1.4, 1.3, 1.1 } },
  green = { macro = '0.07 0.07', size = 6, strength = '1 0.4', flat = true, tint = { 0.5, 0.75, 0.4 } },
}
local ROAD_LOOKS = { 'asphalt', 'gravel', 'soil', 'mountain', 'concrete', 'cobbles' }
local LANDS = { 'canyon', 'snow', 'volcano', 'dunes', 'green' }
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
local startTimer = nil
local lastError = nil
local hidden = false  -- the panel is off the screen
local grounds = ''    -- names of the ground materials that became a road
local counts = { roads = 0, decals = 0 }
local clock = os.clockhp or os.clock

-- helpers -------------------------------------------------------------------------------------

local function levelLoaded()
  return (getMissionFilename and getMissionFilename() or '') ~= ''
end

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

-- Is this terrain material a dirt road? The name counts first, because many maps give a road and a field the same groundmodel. Endless
-- Summer asks the same questions for the ground that turns green, so no material is painted by both.
-- `share`: how much of the material lies under roads, 1 = as much as all of it.
function M.isRoad(name, groundmodel, keepBeaches, share)
  name, groundmodel, share = (name or ''):lower(), (groundmodel or ''):lower(), share or 0
  if hasAny(name, PAVED) or name:find('grass', 1, true) or isRail(name) then return false end
  local paved = hasAny(groundmodel, PAVED)
  if hasAny(name, WAYS) then return not paved end
  if name:find('beach', 1, true) and keepBeaches then return false end
  name = name:gsub('sandstone', 'rock')
  local open = hasAny(name, OPEN_GROUND) and not hasAny(name, CLIFFS) -- "rocky_dirt" is ground, "dirt_cliff" is not
  if not open and hasAny(name, ROCKS) or paved then return false end
  -- gravel is a road only where roads are, it can be a quarry or the bed of a river as well
  if name:find('gravel', 1, true) or groundmodel:find('gravel', 1, true) then return open or share > 0.1 end
  if hasAny(groundmodel, WAYS) then return true end
  if not open and hasAny(groundmodel, ROCKS) then return false end
  return (open or groundmodel:find('grass', 1, true) ~= nil or hasAny(groundmodel, OPEN_GROUND)) and share > UNDER_ROADS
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

-- Every material painted on the map, the largest first: { mat, id, name, road, set, square, area, slots }. road: it is a dirt road
local function terrainLayers()
  local out, seen = {}, {}
  local keepBeaches = mapHasWater()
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
        seen[id] = { mat = mat, id = id, name = name, set = set, square = square,
          road = M.isRoad(name, field(mat, 'groundmodelName'), keepBeaches, survey.share[name]),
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

-- Dirt throws up dust under the wheels, asphalt does not. The tyres get the grip that goes with it.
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
  setTerrainField(layer, 'baseColorBaseTex', ART .. 'terrain/es_' .. name .. '_b_' .. base .. '.color.png')
  setTerrainField(layer, 'baseColorBaseTexSize', metres(layer, 256))

  local macro = pixelSize(set, 'macroTexSize')
  if FINE_SIZES[macro] then
    setTerrainField(layer, 'baseColorMacroTex', ART .. 'terrain/es_macro_b_' .. macro .. '.color.png')
    setTerrainField(layer, 'baseColorMacroTexSize', metres(layer, 60))
    setTerrainField(layer, 'baseColorMacroStrength', look.macro)
  end

  local detail = pixelSize(set, 'detailTexSize')
  if FINE_SIZES[detail] then
    setTerrainField(layer, 'baseColorDetailTex', ART .. 'terrain/es_' .. name .. '_d_' .. detail .. '.color.png')
    setTerrainField(layer, 'baseColorDetailTexSize', metres(layer, look.size))
    setTerrainField(layer, 'baseColorDetailStrength', look.strength)
    setTerrainField(layer, 'normalDetailTex', ART .. 'terrain/es_' .. name .. '_nm_' .. detail .. '.normal.png')
    setTerrainField(layer, 'normalDetailTexSize', metres(layer, look.size))
  end
  if look.flat then
    for key, value in pairs(FLAT) do setTerrainField(layer, key, value) end
  end
  return true
end

local function paintClassic(layer, name)
  setTerrainField(layer, 'diffuseMap', ART .. 'terrain/es_' .. name .. '_b_1024.color.png')
  setTerrainField(layer, 'diffuseSize', metres(layer, 256))
  return true
end

-- All dirt roads on a map use the very same textures. The engine packs and keeps a set for
-- every different combination, so taking over the maps of the largest material saves video memory and loading time.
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
  if newGrip then util.reload() end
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

local ground, town = {}, {}
local standing = nil -- the number of the land all the ground looks like, or nil

-- For Endless Summer: while this mod gives the ground the picture of a land, that one leaves the ground and the plants alone
function M.land() return standing end
local function tellSummer()
  local other = extensions and extensions.isExtensionLoaded and extensions.isExtensionLoaded('endlessSummer') and extensions.endlessSummer
  if other and other.refresh then other.refresh() end
end

function ground.key()
  if town.key() and blocked.scene ~= town.key() then return 'land=' .. settings.scene end
  return settings.roads > 0 and 'roads=' .. settings.roads
end

function ground.apply()
  local land = active.roads:match('^land=(%d+)')
  if land then
    standing = tonumber(land)
    tellSummer() -- it puts back what the map had, at once
  end
  local name = land and LANDS[standing] or ROAD_LOOKS[settings.roads]
  local first, names, sandStays = {}, {}, false -- first: texture set -> the largest material with it
  counts.roads = 0
  for _, layer in ipairs(terrainLayers()) do
    if layer.road or land then
      local model, done = first[layer.set], nil
      if layer.set == '' then
        done = paintClassic(layer, name)
      elseif model and model.square == layer.square then
        done = copyLook(model, layer)
      else
        done = paintPbr(layer, name)
        if done then first[layer.set] = layer end
      end
      if done then
        setGrip(layer, LOOKS[name].grip)
        painted[#painted + 1] = layer
        if not land then
          counts.roads = counts.roads + 1
          names[#names + 1] = layer.name
        end
      end
    elseif layer.name:lower():find('beach', 1, true) and mapHasWater() then
      sandStays = true
    end
  end
  grounds = table.concat(names, ', ')
  readAgain(painted)
  paintDecalRoads(name, sandStays)
end

function ground.revert(leaving)
  for i = #saved, 1, -1 do
    local s = saved[i]
    local mat = scenetree.findObjectById(s.id)
    if mat then mat:setField(s.field, 0, s.value) end
    if s.field == 'groundmodelName' then newGrip = true end
  end
  terrainQueue = {}
  readAgain(painted) -- shows after the next updateTerrain()
  saved, painted = {}, {}
  counts.roads, grounds = 0, ''
  restoreDecalRoads()
  if standing then
    standing = nil
    if not leaving then tellSummer() end
  end
end

-- the grass -------------------------------------------------------------------------------------

local lawn = {}
function lawn.key() return settings.meadow > 0 and tostring(settings.meadow) end
function lawn.apply() grass.set(settings.meadow) end
function lawn.revert() grass.set(0) end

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
  return settings.jump > 0 and at and string.format('%d %d %d %s %.2f %.2f %.2f %.4f %.4f', settings.jump, settings.jumpCount, settings.track, tostring(settings.ring), at[1], at[2], at[3], at[4], at[5])
end
function leap.apply() jump.start(jumpSpot(), settings.jump, settings.jumpCount, settings.ring, settings.track) end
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

-- another scene ---------------------------------------------------------------------------------

-- It stands round what else is there, so with another jump, bridge or closed road it is built again
function town.key() return settings.scene > 0 and scene.has() and table.concat({ settings.scene, scene.stamp(), tostring(span.key()), tostring(leap.key()), tostring(block.key()) }, ' ') end
function town.apply() scene.start(settings.scene, function(x, y) return jump.covers(x, y) or closed.covers(x, y) end) end
function town.revert(leaving) scene.stop(leaving) end

-- control -------------------------------------------------------------------------------------

-- In the order they are switched on. settings: a click on one of them gives a blocked part another try.
-- under: they stand on it or round it, so they go before it is built again
local PARTS = {
  { name = 'roads', part = ground, label = 'Ground', settings = { roads = true, scene = true } },
  { name = 'grass', part = lawn, label = 'Grass', settings = { meadow = true } },
  { name = 'bridge', part = span, label = 'Bridge', settings = { bridge = true }, under = { closed = true, scene = true } },
  { name = 'closed', part = block, label = 'Closed road', settings = { closed = true, bridge = true }, under = { scene = true } },
  { name = 'jump', part = leap, label = 'Jump', settings = { jump = true, jumpCount = true, ring = true, track = true }, under = { scene = true } },
  { name = 'scene', part = town, label = 'Land', settings = { scene = true } },
}

local function attempt(what, fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then
    lastError = what .. ': ' .. tostring(err)
    log('E', TAG, lastError)
  end
  return ok
end

-- What works over several frames, and the name of it in an error
local WORKERS = { { bridge, 'bridge' }, { closed, 'closed road' }, { jump, 'jump' }, { scene, 'land' } }
local function atWork() return bridge.busy or closed.busy or jump.busy or scene.busy or forest.busy end

-- The place on this map the player pinned: { x, y, z, nose x, y, z, roof x, y, z }, or nil
local function pinHere()
  local pin = levelLoaded() and settings.pins[getMissionFilename()]
  if type(pin) ~= 'table' or #pin ~= 9 then return nil end
  for i = 1, 9 do if type(pin[i]) ~= 'number' then return nil end end
  return pin
end

local function sendState()
  local here = levelLoaded()
  local state = { version = VERSION, counts = counts, grounds = grounds, error = lastError, hidden = hidden, level = here, steps = steps,
    test = { busy = meter.busy, doing = meter.doing, results = meter.results }, needsReload = needsReload, busy = change and (change.part and change.part.label or 'FPS') or nil,
    bridgeInfo = bridge.info, bridgeProblem = bridge.problem, jumpInfo = jump.info, jumpProblem = jump.problem, jumpBusy = jump.busy, jumpPlace = here and jumpSpot() ~= nil,
    closedInfo = closed.info, closedProblem = closed.problem, closedBusy = closed.busy, closedPlace = here and closedSpot() ~= nil,
    pin = pinHere() ~= nil, drive = here and scene.state() or {}, placed = { count = placed.count, restored = placed.restored, problem = placed.problem } }
  for key in pairs(DEFAULTS) do state[key] = settings[key] end
  guihooks.trigger('EndlessRoadsState', state)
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
  change = { todo = todo, label = settings.enabled and 'Before' or 'Off' }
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
    for _, other in ipairs(PARTS) do if p.under and p.under[other.name] then switchOff(other) end end -- measured with nothing standing on it
    -- marked active even when it fails half way, so switching off still cleans up
    active[p.name] = p.part.key()
    attempt(p.name, p.part.apply)
    attempt('terrain', updateTerrain)
    restartMeter()
  else
    log('I', TAG, string.format('%s: %d roads on the terrain, %d decal road materials', settings.enabled and 'on' or 'off', counts.roads, counts.decals))
    change = nil
  end
  sendState()
end

-- Is this frame rate so bad that the last part has to go?
local function ruined(fps)
  return change.part and settings.guard and change.fps and fps < BAD_FPS and fps < BAD_SHARE * change.fps
end

local function giveUp(fps)
  note(change.part.label, fps, true)
  blocked[change.part.name] = active[change.part.name]
  switchOff(change.part)
  if change.part.part == town then -- without its mountains the ground goes back too
    switchOff(PARTS[1])
    if ground.key() then table.insert(change.todo, 1, PARTS[1]) end
  end
  attempt('terrain', updateTerrain)
  change.part, change.label = nil, 'Without it'
  restartMeter()
  sendState()
end

-- One frame of a change: `took` seconds long, `working` while a part is still built
local function step(took, working)
  if working then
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
  note(change.part and change.part.label or change.label, fps)
  if not change.part and change.fps and fps < BAD_FPS and fps < BAD_SHARE * change.fps then needsReload = true end
  if not next(active) and change.label == 'Before' then normalFps = fps end
  change.fps = fps
  nextPart()
end

-- `leaving`: the level or the extension goes away, so values go back at once. What the screen shows follows later.
local function revertAll(leaving)
  meter.stop()
  change = nil
  for i = #PARTS, 1, -1 do
    local p = PARTS[i]
    if active[p.name] then attempt(p.name .. ' off', p.part.revert, leaving) end
    active[p.name] = nil
  end
  if leaving then attempt('forest', forest.leave) end
  startTimer = nil
  sendState()
end

local HIGHEST = { meadow = 2, roads = #ROAD_LOOKS, bridge = 8, jump = 2, jumpCount = 12, track = 2, slow = 3, slowTime = 15, scene = #LANDS }
local LOWEST = { jumpCount = 1, track = 1, slowTime = 1 }
local function clampLevel(key, value) return math.max(LOWEST[key] or 0, math.min(HIGHEST[key], math.floor(value))) end

local function loadSettings()
  local file = jsonReadFile(SETTINGS_FILE)
  if type(file) ~= 'table' then
    file = jsonReadFile(BEFORE) or {}
    if file.version ~= 4 then file = {} end -- the last one of the time before
    if not file.designs and file.bridge and file.bridge > 1 then file.bridge = 3 end -- before 1.5: 2 white, 3 blue. Now 3 is the white one
    if not file.enabled then file.roads = nil end
    file.enabled = nil
  end
  settings.version = 1
  for key, default in pairs(DEFAULTS) do
    local value = file[key]
    if type(value) ~= type(default) then value = default end
    settings[key] = value
  end
  for key in pairs(HIGHEST) do settings[key] = clampLevel(key, settings[key]) end
  settings.bridges = type(file.bridges) == 'table' and file.bridges or {} -- level -> spot on its bridge
  settings.closures = type(file.closures) == 'table' and file.closures or {} -- level -> spot and way of the car in front of the closed road
  settings.jumps = type(file.jumps) == 'table' and file.jumps or {} -- level -> spot and way of its jump
  settings.pins = type(file.pins) == 'table' and file.pins or {} -- level -> place, nose and roof of the car that was pinned
  alive.showSmoke(settings.smoke)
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
  meter.stop()
  alive.showSmoke(settings.smoke)
  for _, p in ipairs(PARTS) do
    if p.settings[key] or key == 'enabled' or key == 'guard' then blocked[p.name] = nil end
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

-- From the car: it is broken
function M.repair(id)
  local car = be:getPlayerVehicle(0)
  if car and car:getId() == id and active.jump and settings.mend then attempt('repair', jump.repair, car) end
end

-- From the car: a cannon ball has hit it
function M.struck(k, x, y, z) jump.struck(k, x, y, z) end

-- The buttons of the page Scene. Recording is done on the map as it is
function M.record()
  if not levelLoaded() or scene.busy then return end
  if scene.recording then scene.finish() else
    if settings.scene > 0 then M.set('scene', 0) end
    scene.record()
  end
  sendState()
end
function M.play()
  attempt('replay', scene.play)
  sendState()
end
function M.sceneStart() attempt('scene', scene.toStart) end

-- The button "Forget them": the bridges placed on this map are not put back any more
function M.forget()
  attempt('placed bridges', placed.forget)
  sendState()
end

-- The pin: the button or the key saves where the car stands and how, another one brings it back there, whole. One for each map, kept
-- in the settings. It has nothing to do with the rest, so it also works while the mod is off.
local function watchingReplay() return core_replay and core_replay.state and core_replay.state.state == 'playback' end

function M.pin()
  local car = levelLoaded() and be:getPlayerVehicle(0)
  if not car or watchingReplay() then return end
  local p, d, u = car:getPosition(), car:getDirectionVector(), car:getDirectionVectorUp()
  if u.z < 0.5 then -- on its side or its roof: it comes back on its wheels
    local l = math.sqrt(d.x * d.x + d.y * d.y)
    if l < 0.1 then d, l = { x = 0, y = 1 }, 1 end
    d, u = { x = d.x / l, y = d.y / l, z = 0 }, { x = 0, y = 0, z = 1 }
  end
  settings.pins[getMissionFilename()] = { p.x, p.y, p.z, d.x, d.y, d.z, u.x, u.y, u.z }
  jsonWriteFile(SETTINGS_FILE, settings, true)
  ui_message('Endless Roads: place saved', 3, TAG)
  sendState()
end

function M.pinBack()
  local car, pin = levelLoaded() and be:getPlayerVehicle(0), pinHere()
  if not car or watchingReplay() then return end
  if not pin then
    ui_message('Endless Roads: no place saved on this map yet', 3, TAG)
    return
  end
  attempt('pin', function()
    jump.calm() -- no slow motion and no repair goes along
    spawn.safeTeleport(car, vec3(pin[1], pin[2], pin[3] + 0.1), quatFromDir(vec3(pin[4], pin[5], pin[6]), vec3(pin[7], pin[8], pin[9])), nil, nil, false)
  end)
end

-- The button "Find what costs FPS"
function M.findCost()
  if meter.busy then
    meter.stop()
    return sendState()
  end
  if not levelLoaded() or change or startTimer or atWork() then return end
  local function ours()
    local out = {}
    for _, list in ipairs({ bridge.meshes(), closed.meshes(), scene.meshes() }) do for _, name in ipairs(list) do out[#out + 1] = name end end
    for _, group in ipairs({ 'track', 'course', 'trains', 'lava', 'cannons' }) do for _, name in ipairs(jump.meshes(group)) do out[#out + 1] = name end end
    return out
  end
  local list = { meter.things('All of Endless Roads', meter.named(ours)) }
  for _, g in ipairs({ { 'Jump: track and ramp', 'track' }, { 'Jump: trains or lorries', 'trains' }, { 'Jump: road after it', 'course' }, { 'Jump: lava and rocks', 'lava' }, { 'Jump: cannons', 'cannons' } }) do
    list[#list + 1] = meter.things(g[1], meter.named(function() return jump.meshes(g[2]) end))
  end
  list[#list + 1] = meter.things('Bridge', meter.named(bridge.meshes))
  list[#list + 1] = meter.things('Closed road', meter.named(closed.meshes))
  list[#list + 1] = meter.things('Land', meter.named(scene.meshes))
  if settings.smoke then
    list[#list + 1] = { label = 'Smoke', wait = 6, hide = function() return alive.showSmoke(false) end, show = function() alive.showSmoke(settings.smoke) end }
  end
  list[#list + 1] = meter.things('Trees and palms', meter.classes('Forest'))
  list[#list + 1] = meter.things('Grass and plants', meter.classes('GroundCover'))
  meter.start(list)
  sendState()
end

function M.toggle()
  M.set('enabled', not settings.enabled)
  ui_message('Endless Roads: ' .. (settings.enabled and 'ON' or 'OFF'), 3, TAG)
end

-- Numpad 6: takes the panel off the screen, or brings it back. Not kept in the settings: after the next start of the game it is there again.
function M.panel()
  hidden = not hidden
  guihooks.trigger('EndlessRoadsPanel', { hidden = hidden })
end

-- The game moves its camera with numpad 6. Our key has an action map of its own, which has to be asked before the game's maps, else both
-- would answer. The game makes the map when it reads the keys, so it can be missing at first.
local listening, listenWait = false, 0
local function keyMap() return scenetree.findObject('EndlessRoadsActionMap') end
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
  log('I', TAG, 'version ' .. VERSION)
  for _, layer in ipairs(terrainLayers()) do
    local set = layer.set ~= '' and scenetree.findObject(layer.set)
    log('I', TAG, string.format('terrain "%s" groundmodel "%s" -> %s (%.0f %% under roads), set "%s" base %s macro %s detail %s, now %s', layer.name,
      field(layer.mat, 'groundmodelName'), layer.road and 'dirt road' or 'unchanged', (survey.share[layer.name] or 0) * 100, layer.set,
      set and field(set, 'baseTexSize') or '-', set and field(set, 'macroTexSize') or '-', set and field(set, 'detailTexSize') or '-',
      field(layer.mat, layer.set ~= '' and 'baseColorBaseTex' or 'diffuseMap')))
  end
  local at, info = bridgeSpot(), bridge.info
  log('I', TAG, 'bridge: ' .. (at and string.format('chosen at %.1f %.1f %.1f, ', at[1], at[2], at[3]) or 'none chosen, ')
    .. (info and string.format('design %d, %d m, %d arches, %d lamps', settings.bridge, info.length, info.arches, info.lamps) or bridge.problem or 'as it is'))
  local j = jump.info
  log('I', TAG, 'jump: ' .. (j and string.format('%d x kind %d, gap %d m, %d km/h, run-up %d m, %d m above the ground, then %d m of hard ground, %d m down, best %s', settings.jumpCount, settings.jump, j.gap, j.speed, j.run, j.high, j.long, j.down, tostring(j.best))
    or jump.problem or jumpSpot() and 'a place is chosen' or 'none'))
  log('I', TAG, 'closed road: ' .. (closed.info and string.format('%d m behind the car', closed.info.long) or closed.problem or closedSpot() and 'a place is chosen' or 'none'))
  log('I', TAG, 'decal road materials with the look of the dirt roads: ' .. counts.decals)
  local d = scene.state()
  log('I', TAG, 'scene: ' .. (d.metres and string.format('%d m recorded, %d jumps, replay %s, land %s', d.metres, #(d.jumps or {}), tostring(d.replay), tostring(settings.scene)) or 'nothing recorded') .. (d.problem and ', ' .. d.problem or ''))
  for _, st in ipairs(steps) do
    log('I', TAG, string.format('%s: %d FPS%s', st.label, st.fps, st.off and ', switched off' or ''))
  end
  log('I', TAG, 'video memory: ' .. videoMemory())
  log('I', TAG, 'last error: ' .. tostring(lastError))
end

M.requestState = sendState

-- For Endless Summer: this mod still has something to build. It waits, so that no palm grows into a bridge or a mountain
function M.starting() return startTimer ~= nil or change ~= nil or atWork() end

-- hooks ---------------------------------------------------------------------------------------

local function scheduleStart()
  if settings.enabled and not next(active) then startTimer = START_DELAY end
end

local keepBroken, jumpBroken, sceneBroken, grassBroken = false, false, false, false

local function work(part, name)
  local err = part.update()
  if err then
    lastError = name .. ': ' .. err
    log('E', TAG, lastError)
  end
end

function M.onUpdate(dtReal, dtSim)
  local now = clock()
  local took = lastFrame and now - lastFrame or 0
  lastFrame = now
  if not listening then listen(dtReal) end
  local working = atWork()
  if forest.busy then
    work(forest, 'trees')
  else
    for _, w in ipairs(WORKERS) do
      if w[1].busy then
        work(w[1], w[2])
        break
      end
    end
  end
  if active.bridge and not attempt('bridge lamps', bridge.shine, dtReal) then bridge.darken() end
  if active.jump and not jumpBroken then
    local paused = simTimeAuthority and simTimeAuthority.getPause()
    jumpBroken = not attempt('jump', jump.watch, dtReal, paused and 0 or dtSim or dtReal, settings.slow, settings.slowTime, settings.mend)
  end
  if not grassBroken then grassBroken = not attempt('grass', grass.watch, dtReal) end
  if scene.recording and not sceneBroken then sceneBroken = not attempt('recording', scene.follow, dtSim or dtReal) end
  if meter.busy then
    if change or startTimer or working then meter.stop() -- something is built, that would be measured too
    elseif not attempt('FPS test', meter.update, took) then meter.stop() end
  end
  if jump.changed or closed.changed or scene.changed or meter.changed then
    jump.changed, closed.changed, scene.changed, meter.changed = false, false, false, false
    sendState()
  end
  if settings.keep and not keepBroken and levelLoaded() then keepBroken = not attempt('placed bridges', placed.update, dtReal) end
  if placed.changed then
    placed.changed = false
    sendState()
  end
  if change then step(took, working) end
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
function M.onVehicleResetted(id)
  local car = be:getPlayerVehicle(0)
  if car and car:getId() == id then attempt('jump', jump.onVehicleReset, car) end
end
function M.onClientEndMission()
  revertAll(true)
  terrainQueue, newGrip = {}, false
  survey, normalFps = nil, nil -- the level's materials go with it
  bridge.onLevelEnd()
  jump.onLevelEnd()
  closed.onLevelEnd()
  scene.onLevelEnd()
  jumpBroken, sceneBroken, grassBroken = false, false, false
  placed.forgetLevel()
end
function M.onExtensionUnloaded()
  stopListening()
  revertAll(false)
  updateTerrain()
  while forest.busy do forest.update() end
end

-- Lua reload (Ctrl+L): the originals would be lost with this module, so they go back first
function M.onSerialize()
  stopListening()
  if scene.recording then attempt('recording', scene.finish) end
  revertAll(true)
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
