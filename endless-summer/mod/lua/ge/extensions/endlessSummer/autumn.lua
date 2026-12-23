-- Endless Summer: birches, beeches and oaks in autumn colours.
--
-- The trees are the game's own, from East Coast USA, where they are green. Far away the engine shows a flat picture of
-- a tree, taken once from its shape. For these shapes green pictures come with the game, so colouring the leaf
-- materials would leave the far trees green. Each tree therefore gets a copy of its shape in the game's temp folder
-- that names leaf materials of ours. The engine then takes the far pictures from the coloured copy, once, and keeps them.
-- (The method comes from BeamNG.Earth, the first idea of the colours from rally-academy, both MIT.)

local M = {
  ours = {},        -- names of the leaf materials made here
  green = 0,        -- trees that could not be coloured
}

local TAG = 'endlessSummer'
local TREES = '/levels/east_coast_usa/art/shapes/trees/'
local FOLDER = '/temp/endlessSummer/'
local VERSION = 1   -- in the name of the folder. Count it up with any change of the colours: the far pictures are kept
local SHARED = { 'main.materials.json', 'common/main.materials.json' } -- bark and branches

local KINDS = {
  aspen = { folder = 'trees_aspen/', leaves = { 'Birch_Leaves_01', 'm_birch_leaves_distant' } },
  beech = { folder = 'trees_beech/', leaves = { 'beech_leaves', 'beech_blocker', 'm_beech_leaves_distant' } },
  oak = { folder = 'trees_oak/', leaves = { 'oak_leaves_01', 'oak_leaves_02', 'oak_leaves_03', 'm_oak_leaves_distant' } },
}

-- The leaf pictures are green, so red has to go far above 1. key: the third letter of the new names
local COLOURS = {
  yellow = { key = 'y', tint = { 2.9, 1.7, 0.35 } },
  gold = { key = 'g', tint = { 3.0, 1.45, 0.35 } },
  amber = { key = 'a', tint = { 2.7, 1.0, 0.3 } },
  rust = { key = 'r', tint = { 2.5, 0.72, 0.28 } },
  red = { key = 'd', tint = { 2.5, 0.5, 0.25 } },
}

local folder = nil  -- of the copies, once their materials are loaded in this level

-- As long as the old one, so that it can take its place in the middle of a file
local function newName(old, colour) return 'es' .. COLOURS[colour].key .. old:sub(4) end

local function copy(value)
  if type(value) ~= 'table' then return value end
  local out = {}
  for k, v in pairs(value) do out[k] = copy(v) end
  return out
end

-- Loads what is missing of a material file. A material the map has already must not be loaded again: the map uses it.
local function loadMissing(file, dir, n)
  local missing, any, some = {}, false, false
  for name, def in pairs(jsonReadFile(file) or {}) do
    if scenetree.findObject(name) then some = true else missing[name], any = def, true end
  end
  if not any then return end
  if some then
    file = dir .. 'missing' .. n .. '.materials.json'
    jsonWriteFile(file, missing, true)
  end
  loadJsonMaterialsFile(file)
end

-- The leaves of all trees in `plants`, coloured
local function colouredMaterials(plants)
  local out = {}
  for _, plant in ipairs(plants) do
    local kind, tint = KINDS[plant.kind], COLOURS[plant.colour].tint
    local stock = jsonReadFile(TREES .. kind.folder .. 'main.materials.json') or {}
    for _, old in ipairs(kind.leaves) do
      local mat, name = copy(stock[old]), newName(old, plant.colour)
      local stage = mat and mat.Stages and mat.Stages[1]
      if stage then
        local f = stage.baseColorFactor or { 1, 1, 1, 1 }
        stage.baseColorFactor = { f[1] * tint[1], f[2] * tint[2], f[3] * tint[3], f[4] or 1 }
        mat.name, mat.mapTo, mat.persistentId = name, name, nil
        out[name] = mat
      end
    end
  end
  return out
end

-- Everything the shapes need. It has to be there before the first tree is, the far picture is taken only once.
function M.load(plants, pace)
  if folder then return end
  local game = tostring(beamng_versionb or beamng_version or 'x'):gsub('[^%w%.]', '_')
  local dir = FOLDER .. 'autumn_' .. VERSION .. '_' .. game .. '/'
  FS:directoryCreate(dir)
  local files, found = {}, false
  for _, file in ipairs(SHARED) do files[#files + 1] = TREES .. file end
  for _, kind in pairs(KINDS) do files[#files + 1] = TREES .. kind.folder .. 'main.materials.json' end
  for i, file in ipairs(files) do
    if FS:fileExists(file) then
      loadMissing(file, dir, i)
      found = true
      pace()
    end
  end
  if not found then error('the game\'s East Coast USA map was not found, no autumn trees') end

  local file, materials = dir .. 'autumn.materials.json', colouredMaterials(plants)
  jsonWriteFile(file, materials, true)
  loadMissing(file, dir, 'Leaves')
  M.ours, M.green = {}, 0
  for name in pairs(materials) do M.ours[name] = scenetree.findObject(name) and true or nil end
  folder = dir
end

local function readAll(path)
  local file = assert(io.open(path, 'rb'))
  local bytes = file:read('*a')
  file:close()
  return bytes
end

local function writeAll(path, bytes)
  local file = assert(io.open(path, 'wb'))
  file:write(bytes)
  file:close()
end

-- The bytes of a compiled shape with other leaf materials. A name stands in it once, after a byte with its length.
local function recolour(bytes, plant)
  local changed = false
  for _, old in ipairs(KINDS[plant.kind].leaves) do
    local text, new = string.char(0xa0 + #old) .. old, newName(old, plant.colour)
    local at = bytes:find(text, 1, true)
    if at then
      assert(M.ours[new], 'no material ' .. new)
      assert(not bytes:find(text, at + 1, true), old .. ' stands in it twice')
      bytes = bytes:sub(1, at) .. new .. bytes:sub(at + #text)
      changed = true
    end
  end
  assert(changed, 'none of its leaves found')
  return bytes
end

-- The file of a plant { shape, kind, colour }: its coloured copy, or the game's green tree when that does not work
function M.shapeFile(plant)
  local stock = TREES .. KINDS[plant.kind].folder .. plant.shape
  local mine = folder .. plant.shape .. '_' .. plant.colour .. '.cdae'
  if FS:fileExists(mine) then return mine end
  local ok, err = pcall(function()
    writeAll(mine, recolour(readAll(stock .. '.cdae'), plant))
    assert(FS:fileExists(mine), 'could not write it')
  end)
  if ok then return mine end
  log('W', TAG, 'no autumn colours for ' .. stock .. ': ' .. tostring(err))
  M.green = M.green + 1
  return stock .. '.dae'
end

function M.onLevelEnd() folder, M.ours = nil, {} end

return M
