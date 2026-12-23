-- Endless Summer: turns any map green, deserts and snow included.
--
-- Four independent parts, each with apply() and revert():
--   terrain  natural terrain materials get green textures (roads and beaches stay)
--   grass    GroundCover objects grow 3D grass and flowers on those materials
--   plants   dry bushes, grass and leaves are tinted green
--   sky      fewer clouds, less fog
-- Everything is runtime only. Switching off puts the original values back.

local M = {}

local TAG = 'endlessSummer'
local SETTINGS_FILE = 'settings/endlessSummer.json'
local ART = '/art/endlessSummer/'
local GRASS_MATERIAL = 'endlessSummer_grass'
local COVER_PREFIX = 'endlessSummer_cover_'
local MAX_COVERS = 8          -- GroundCover objects at once, one per terrain layer
local PLANTS_PER_FRAME = 8    -- material reloads per frame, so switching does not freeze the game
local START_DELAY = 1.5       -- seconds after a level start before the map is changed

local DEFAULTS = {
  enabled = false,
  terrain = true,
  rocks = true,     -- moss on rocks and cliffs
  beaches = true,   -- keep beach sand on maps that have water
  grass = 2,        -- 0 off, 1 low, 2 medium, 3 high
  flowers = true,
  plants = true,
  sky = true,
}

local COVER_LEVELS = {
  { maxElements = 6000,  radius = 55,  gridSize = 7 },
  { maxElements = 14000, radius = 75,  gridSize = 9 },
  { maxElements = 28000, radius = 100, gridSize = 11 },
}

-- uv = the cell in the grass atlas: x y width height
local COVER_TYPES = {
  { uv = '0 0 0.5 0.5',     p = 0.64, min = 0.22, max = 0.45, slope = 42, clump = 6 },
  { uv = '0.5 0 0.5 0.5',   p = 0.22, min = 0.45, max = 0.85, slope = 35, clump = 4 },
  { uv = '0 0.5 0.5 0.5',   p = 0.08, min = 0.25, max = 0.45, slope = 30, clump = 5, flower = true },
  { uv = '0.5 0.5 0.5 0.5', p = 0.06, min = 0.30, max = 0.55, slope = 30, clump = 4, flower = true },
}

-- Pixel sizes the textures ship in. A terrain texture must have exactly the size its texture set asks for.
local BASE_SIZES = { [512] = true, [1024] = true, [2048] = true, [4096] = true, [8192] = true }
local FINE_SIZES = { [512] = true, [1024] = true, [2048] = true }

local settings = {}
local active = {}     -- part name -> key it was applied with
local saved = {}      -- terrain: list of { id, field, value }
local plants = {}     -- material id -> { field, value }
local plantQueue = {} -- { id, field, value }
local covers = {}     -- names of our GroundCover objects
local env = {}        -- field -> { before, set }
local startTimer = nil
local lastError = nil
local counts = { terrain = 0, grass = 0, plants = 0 }

-- helpers -------------------------------------------------------------------------------------

local function levelLoaded()
  return (getMissionFilename and getMissionFilename() or '') ~= ''
end

local function field(obj, name)
  local ok, value = pcall(function() return obj:getField(name, 0) end)
  return ok and value ~= nil and tostring(value) or ''
end

local function hasAny(text, words)
  for _, word in ipairs(words) do
    if text:find(word, 1, true) then return true end
  end
  return false
end

local function objectsOf(class)
  local out = {}
  for _, key in ipairs(scenetree.findClassObjects(class) or {}) do
    local obj = scenetree.findObject(key)
    if obj then out[#out + 1] = obj end
  end
  return out
end

-- terrain -------------------------------------------------------------------------------------

local PAVED = { 'asphalt', 'concrete', 'tarmac', 'pavement', 'paving', 'cobble', 'brick', 'sidewalk',
  'runway', 'parking', 'rumble', 'metal', 'wood', 'plastic', 'rubber', 'glass', 'curb', 'kerb' }
local TRACKS = { 'road', 'track', 'path', 'trail', 'gravel', 'railway' }
local ROCKS = { 'rock', 'cliff', 'stone', 'boulder', 'slickrock', 'mountain' }
local OPEN_GROUND = { 'sand', 'dirt', 'mud', 'desert', 'dune', 'dust', 'soil', 'earth', 'clay', 'ground',
  'salt', 'playa', 'snow', 'ice', 'frost', 'forest', 'leaves', 'field' }

-- What a terrain material becomes: 'lush', 'meadow', 'moss', or nil to leave it alone.
-- The name counts first, because many maps give a road and a field the same groundmodel.
function M.classify(name, groundmodel, keepBeaches, rocks)
  name, groundmodel = (name or ''):lower(), (groundmodel or ''):lower()
  if hasAny(name, PAVED) then return nil end
  if name:find('grass', 1, true) then return 'lush' end
  if hasAny(name, TRACKS) then return nil end
  if name:find('beach', 1, true) and keepBeaches then return nil end
  if hasAny(name, ROCKS) then return rocks and 'moss' or nil end
  if hasAny(groundmodel, PAVED) or hasAny(groundmodel, TRACKS) then return nil end
  if groundmodel:find('grass', 1, true) then return 'lush' end
  if hasAny(name, OPEN_GROUND) then return 'meadow' end
  if hasAny(groundmodel, ROCKS) then return rocks and 'moss' or nil end
  if hasAny(groundmodel, OPEN_GROUND) then return 'meadow' end
  return nil
end

local function mapHasWater()
  return #(scenetree.findClassObjects('WaterPlane') or {}) > 0
    or #(scenetree.findClassObjects('WaterBlock') or {}) > 0
end

-- Every material painted on the map: { mat, name, kind, set }
local function terrainLayers()
  local out, seen = {}, {}
  local keepBeaches = settings.beaches and mapHasWater()
  for _, block in ipairs(objectsOf('TerrainBlock')) do
    local set = field(block, 'materialTextureSet')
    for i = 0, block:getMaterialCount() - 1 do
      local mat = block:getMaterial(i)
      local id = mat and mat:getId()
      if id and not seen[id] then
        seen[id] = true
        local name = mat:getInternalName() or ''
        out[#out + 1] = { mat = mat, id = id, name = name, set = set,
          kind = M.classify(name, field(mat, 'groundmodelName'), keepBeaches, settings.rocks) }
      end
    end
  end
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

local function paintPbr(layer)
  local set = scenetree.findObject(layer.set)
  local base = set and pixelSize(set, 'baseTexSize')
  if not BASE_SIZES[base] then
    log('W', TAG, 'terrain "' .. layer.name .. '" left alone: base texture size ' .. tostring(base))
    return false
  end
  setTerrainField(layer, 'baseColorBaseTex', ART .. 'terrain/es_' .. layer.kind .. '_b_' .. base .. '.color.png')
  setTerrainField(layer, 'baseColorBaseTexSize', '256')

  local macro = pixelSize(set, 'macroTexSize')
  if FINE_SIZES[macro] then
    setTerrainField(layer, 'baseColorMacroTex', ART .. 'terrain/es_macro_b_' .. macro .. '.color.png')
    setTerrainField(layer, 'baseColorMacroTexSize', '60')
    setTerrainField(layer, 'baseColorMacroStrength', '0.12 0.18')
  end

  -- rocks keep their own close-up detail, so they still look like rock under the moss
  local detail = pixelSize(set, 'detailTexSize')
  if FINE_SIZES[detail] and layer.kind ~= 'moss' then
    setTerrainField(layer, 'baseColorDetailTex', ART .. 'terrain/es_detail_b_' .. detail .. '.color.png')
    setTerrainField(layer, 'baseColorDetailTexSize', '3')
    setTerrainField(layer, 'baseColorDetailStrength', '0.3 0')
    setTerrainField(layer, 'normalDetailTex', ART .. 'terrain/es_detail_nm_' .. detail .. '.normal.png')
    setTerrainField(layer, 'normalDetailTexSize', '3')
  end
  return true
end

local function paintClassic(layer)
  setTerrainField(layer, 'diffuseMap', ART .. 'terrain/es_' .. layer.kind .. '_b_1024.color.png')
  setTerrainField(layer, 'diffuseSize', '256')
  return true
end

local function reloadTerrain()
  if reloadTerrainMaterials then
    reloadTerrainMaterials()
  else
    log('W', TAG, 'reloadTerrainMaterials is missing in this game version')
  end
end

local terrain = {}

function terrain.key()
  return settings.terrain and ('rocks=' .. tostring(settings.rocks) .. ' beaches=' .. tostring(settings.beaches))
end

function terrain.apply()
  counts.terrain = 0
  for _, layer in ipairs(terrainLayers()) do
    if layer.kind then
      local paint = layer.set ~= '' and paintPbr or paintClassic
      if paint(layer) then counts.terrain = counts.terrain + 1 end
    end
  end
  if counts.terrain > 0 then reloadTerrain() end
end

function terrain.revert(leaving)
  local changed = #saved > 0
  for i = #saved, 1, -1 do
    local s = saved[i]
    local mat = scenetree.findObjectById(s.id)
    if mat then mat:setField(s.field, 0, s.value) end
  end
  saved = {}
  counts.terrain = 0
  if changed and not leaving then reloadTerrain() end
end

-- grass ---------------------------------------------------------------------------------------

local grass = {}

function grass.key()
  return settings.grass > 0 and table.concat({ settings.grass, tostring(settings.flowers), tostring(settings.beaches) }, ' ')
end

local function growOn(layerName, index)
  local level = COVER_LEVELS[settings.grass]
  local name = COVER_PREFIX .. index
  local old = scenetree.findObject(name)
  if old then old:delete() end

  local cover = createObject('GroundCover')
  local function set(key, i, value) cover:setField(key, i, tostring(value)) end
  set('material', 0, GRASS_MATERIAL)
  set('radius', 0, level.radius)
  set('dissolveRadius', 0, level.radius * 0.7)
  set('gridSize', 0, level.gridSize)
  set('maxElements', 0, level.maxElements)
  set('reflectScale', 0, 0)
  set('zOffset', 0, -0.02)
  set('seed', 0, 100 + index)
  set('windGustLength', 0, 20)
  set('windGustFrequency', 0, 0.15)
  set('windGustStrength', 0, 0.12)
  set('windTurbulenceFrequency', 0, 1.2)
  set('windTurbulenceStrength', 0, 0.04)
  local slot = 0
  for _, t in ipairs(COVER_TYPES) do
    if settings.flowers or not t.flower then
      set('billboardUVs', slot, t.uv)
      set('layer', slot, layerName)
      set('probability', slot, t.p)
      set('sizeMin', slot, t.min)
      set('sizeMax', slot, t.max)
      set('sizeExponent', slot, 1.3)
      set('windScale', slot, 1)
      set('maxSlope', slot, t.slope)
      set('minElevation', slot, -99999)
      set('maxElevation', slot, 99999)
      set('minClumpCount', slot, 1)
      set('maxClumpCount', slot, t.clump)
      set('clumpExponent', slot, 1.2)
      set('clumpRadius', slot, 1.6)
      slot = slot + 1
    end
  end
  cover.canSave = false
  cover:registerObject(name)
  if scenetree.MissionGroup then scenetree.MissionGroup:addObject(cover) end
  pcall(function() cover:postApply() end)
  covers[#covers + 1] = name
end

function grass.apply()
  if not scenetree.findObject(GRASS_MATERIAL) then
    loadJsonMaterialsFile(ART .. 'grass/main.materials.json')
  end
  for _, layer in ipairs(terrainLayers()) do
    if (layer.kind == 'lush' or layer.kind == 'meadow') and layer.name ~= '' then
      if #covers >= MAX_COVERS then
        log('W', TAG, 'no 3D grass on "' .. layer.name .. '": limit of ' .. MAX_COVERS .. ' layers')
      else
        growOn(layer.name, #covers + 1)
      end
    end
  end
  counts.grass = #covers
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

-- Green tint for a plant material, or nil when it is not a plant. `text` is its name and texture path.
function M.plantTint(text, alphaTest)
  text = text:lower()
  if not alphaTest or text:find('vehicles/', 1, true) or text:find(TAG:lower(), 1, true) then return nil end
  -- the level's own folder name says nothing about one material, and a street is not a tree
  if not hasAny(text:gsub('levels/[^/]+/', ''):gsub('street', ''), PLANTS) then return nil end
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

function greenery.key() return settings.plants and 'on' end

function greenery.apply()
  flushPlants(math.huge) -- a revert may still be waiting, its values must be back before they are read again
  for _, mat in ipairs(objectsOf('Material')) do
    local pbr = (tonumber(field(mat, 'version')) or 1) >= 1.5
    local text = (mat:getName() or '') .. ' ' .. field(mat, pbr and 'baseColorMap' or 'colorMap')
    local alphaTest = field(mat, 'alphaTest')
    local tint = M.plantTint(text, alphaTest == '1' or alphaTest == 'true')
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
    else
      plantQueue[#plantQueue + 1] = { id = id, field = p.field, value = p.value }
    end
  end
  plants = {}
  counts.plants = 0
end

-- sky -----------------------------------------------------------------------------------------

local ENV = {
  { name = 'cloud', get = 'getCloudCover', set = 'setCloudCover', summer = function(v) return math.min(v, 0.15) end },
  { name = 'fog', get = 'getFogDensity', set = 'setFogDensity', summer = function(v) return v * 0.5 end },
}

local sky = {}

function sky.key() return settings.sky and 'on' end

function sky.apply()
  for _, e in ipairs(ENV) do
    local before = tonumber(core_environment[e.get]() or nil)
    if before then
      core_environment[e.set](e.summer(before))
      env[e.name] = { before = before, set = tonumber(core_environment[e.get]()) or e.summer(before) }
    end
  end
end

function sky.revert()
  for _, e in ipairs(ENV) do
    local was = env[e.name]
    local now = was and tonumber(core_environment[e.get]() or nil)
    -- a value the player changed in the meantime stays theirs
    if now and math.abs(now - was.set) <= math.abs(was.set) * 0.01 + 1e-7 then
      core_environment[e.set](was.before)
    end
  end
  env = {}
end

-- control -------------------------------------------------------------------------------------

local PARTS = {
  { name = 'terrain', part = terrain },
  { name = 'grass', part = grass },
  { name = 'plants', part = greenery },
  { name = 'sky', part = sky },
}

local function attempt(what, fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then
    lastError = what .. ': ' .. tostring(err)
    log('E', TAG, lastError)
  end
  return ok
end

local function sendState()
  local state = { counts = counts, error = lastError, level = levelLoaded() }
  for key in pairs(DEFAULTS) do state[key] = settings[key] end
  guihooks.trigger('EndlessSummerState', state)
end

-- Brings every part to what the settings ask for. Only parts whose settings changed are touched.
local function sync()
  if not levelLoaded() then return end
  lastError = nil
  for _, p in ipairs(PARTS) do
    local want = settings.enabled and p.part.key() or nil
    if active[p.name] ~= want then
      if active[p.name] then attempt(p.name .. ' off', p.part.revert) end
      active[p.name] = nil
      if want then
        -- marked active even when it fails half way, so switching off still cleans up
        active[p.name] = want
        attempt(p.name, p.part.apply)
      end
    end
  end
  log('I', TAG, string.format('%s: %d terrain materials, %d grass layers, %d plant materials',
    settings.enabled and 'on' or 'off', counts.terrain, counts.grass, counts.plants))
end

-- `leaving`: the level or the extension goes away, so values go back at once and nothing is reloaded.
local function revertAll(leaving)
  for i = #PARTS, 1, -1 do
    local p = PARTS[i]
    if active[p.name] then attempt(p.name .. ' off', p.part.revert, leaving) end
    active[p.name] = nil
  end
  startTimer = nil
end

local function loadSettings()
  local file = jsonReadFile(SETTINGS_FILE) or {}
  for key, default in pairs(DEFAULTS) do
    local value = file[key]
    if type(value) ~= type(default) then value = default end
    settings[key] = value
  end
  settings.grass = math.max(0, math.min(#COVER_LEVELS, math.floor(settings.grass)))
end

function M.set(key, value)
  if DEFAULTS[key] == nil or type(value) ~= type(DEFAULTS[key]) then
    log('E', TAG, 'unknown setting or wrong type: ' .. tostring(key))
    return
  end
  if key == 'grass' then value = math.max(0, math.min(#COVER_LEVELS, math.floor(value))) end
  settings[key] = value
  jsonWriteFile(SETTINGS_FILE, settings, true)
  startTimer = nil
  sync()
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

-- For bug reports: writes what the mod sees on this map to the console and beamng.log
function M.report()
  for _, layer in ipairs(terrainLayers()) do
    log('I', TAG, string.format('terrain "%s" groundmodel "%s" -> %s', layer.name,
      field(layer.mat, 'groundmodelName'), layer.kind or 'unchanged'))
  end
  log('I', TAG, 'last error: ' .. tostring(lastError))
end

M.requestState = sendState

-- hooks ---------------------------------------------------------------------------------------

local function scheduleStart()
  if settings.enabled and not next(active) then startTimer = START_DELAY end
end

function M.onUpdate(dtReal)
  if #plantQueue > 0 then attempt('plants', flushPlants, PLANTS_PER_FRAME) end
  if startTimer then
    startTimer = startTimer - dtReal
    if startTimer <= 0 then
      startTimer = nil
      sync()
      sendState()
    end
  end
end

function M.onExtensionLoaded()
  loadSettings()
  if levelLoaded() then scheduleStart() end
end

M.onClientStartMission = scheduleStart
function M.onClientEndMission() revertAll(true) end
function M.onExtensionUnloaded() revertAll(false) flushPlants(math.huge) end

-- Lua reload (Ctrl+L): the originals would be lost with this module, so they go back first
function M.onSerialize()
  revertAll(true)
  return {}
end

-- The world editor must never save our textures into the map
function M.onEditorBeforeSaveLevel() revertAll(true) end
M.onEditorAfterSaveLevel = scheduleStart

return M
