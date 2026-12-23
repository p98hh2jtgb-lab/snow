-- Endless Summer, the jungle: palms and tropical bushes over the whole map.
--
-- The plants are the game's own, from Jungle Rock Island, used by path. They go into one Forest
-- object of our own, so the map's forest file is never touched. (Up to 0.3 there was one Forest per map tile,
-- 64 and more. The game ran at 1 FPS with the jungle and at 14 after it was gone, probably because of them.) The map's own trees and bushes
-- are taken out of its forest while the jungle is on and put back afterwards.
--
-- All of it runs in a coroutine that uses a few milliseconds per frame, nearest tiles first.

local util = require('ge/extensions/endlessSummer/util')
local hasAny, objectsOf = util.hasAny, util.objectsOf
local floor, sqrt, sin = math.floor, math.sqrt, math.sin

local M = { planted = 0, taken = 0, busy = false }

local TAG = 'endlessSummer'
local SHAPES = '/levels/jungle_rock_island/art/shapes/trees/'
local FOREST = 'endlessSummer_jungle'
local ITEM_PREFIX = 'endlessSummer_item_'
local FRAME_BUDGET = 0.005   -- seconds of work per frame
local BATCH = 1500           -- plants put into or taken out of a forest per frame
local TILE = 256             -- metres, the map is planted tile by tile
local MASK = 4               -- metres, cell size of the "no plants here" map
local SPACING = 5            -- metres, at most one plant per cell of this size
local ROAD_MARGIN = 3        -- metres kept free beside a road
local PARKING = 10           -- metres kept free round vehicles and spawn points
local MAX_SLOPE = 0.75       -- height change per metre

-- step: metres between planting spots. max: most spots on a map, so that huge maps get a wider step.
local LEVELS = {
  { step = 22, max = 8000 },
  { step = 16, max = 16000 },
  { step = 12, max = 28000 },
}

local PALM_WIND = { radius = 0.5, windScale = 0.5, trunkBendScale = 0.05, branchAmp = 0.1, detailAmp = 1.5, detailFreq = 0.2 }
local BUSH_WIND = { radius = 0.5, windScale = 0.4, trunkBendScale = 0.02, branchAmp = 0.05, detailAmp = 0.5, detailFreq = 1 }

-- share: how often a plant is picked within its group. Few shapes, because each brings its own textures.
-- palm_short is left out: two of its leaf materials are missing in the game.
local PLANTS = {
  tree = {
    { shape = 'trees_palm/palm_tall', share = 0.30 },
    { shape = 'trees_palm/palm_medium', share = 0.38 },
    { shape = 'trees_palm/palm_small', share = 0.32 },
    solid = true, wind = PALM_WIND,
  },
  bush = {
    { shape = 'tropical_wide_leaves/tropical_plant_02_a', share = 0.4 },
    { shape = 'tropical_wide_leaves/tropical_plant_03_a', share = 0.3 },
    { shape = 'tropical_wide_leaves/tropical_plant_01_b', share = 0.3 },
    solid = false, wind = BUSH_WIND,
  },
}

local tasks = {}             -- the work to do, in order: { kind, co = coroutine }
local frameStart = 0
local swapped = {}           -- the map's own plants we took out: { forest = id, item }
local made = {}              -- the items in our Forest
local hurry = false          -- no pauses: the level or the Lua state goes away
local materialsLoaded = false

local clock = os.clockhp or os.clock

local function pace()
  if not hurry and clock() - frameStart > FRAME_BUDGET then coroutine.yield() end
end

-- Called for every item changed in a forest. The engine goes through all items of a shape again in each
-- frame that changes one, so the changes come in batches.
local changes = 0
local function changed()
  changes = changes + 1
  if changes >= BATCH then
    changes = 0
    if not hurry then coroutine.yield() end
  end
end

-- Its own random numbers, so the same map always gets the same jungle
local seed = 1
local function random()
  seed = seed * 16807 % 2147483647
  return seed / 2147483647
end

local function key(x, y, size) return floor(x / size) * 65536 + floor(y / size) end

-- What replaces a plant of the map's own forest: 'tree', 'bush', or nil to leave the item alone.
local KEEP = { 'palm', 'tropical', 'vine', 'grass', 'dead', 'stump', 'fallen', 'log', 'branch', 'rock' }
local BUSH = { 'bush', 'shrub', 'sage', 'fern', 'cactus', 'yucca' }
local TREE = { 'tree', 'pine', 'spruce', 'conifer', 'juniper' }
function M.replacement(shapeFile)
  local path = shapeFile:lower():gsub('street', '')
  if path:find('jungle_rock_island', 1, true) then return nil end
  path = path:gsub('^/?levels/[^/]+/', '') -- the name of the map says nothing about the plant
  if hasAny(path, KEEP) then return nil end
  if hasAny(path:match('[^/]*$'), BUSH) then return 'bush' end
  return hasAny(path, TREE) and 'tree' or nil
end

local function loadMaterials()
  if materialsLoaded then return end
  local files = FS:findFiles(SHAPES, '*materials.json', -1, true, false)
  if #files == 0 then error('the game\'s Jungle Rock Island map was not found, no palms') end
  for _, file in ipairs(files) do
    loadJsonMaterialsFile(file)
    pace()
  end
  materialsLoaded = true
end

local function itemType(plant, group)
  local name = ITEM_PREFIX .. plant.shape:match('[^/]+$')
  local data = scenetree.findObject(name)
  if data then return data end
  data = worldEditorCppApi and worldEditorCppApi.createObject('TSForestItemData') or createObject('TSForestItemData')
  data:setField('shapeFile', 0, SHAPES .. plant.shape .. '.dae')
  data:setField('collidable', 0, group.solid and '1' or '0')
  for name, value in pairs(group.wind) do data:setField(name, 0, tostring(value)) end
  data.canSave = false
  data:registerObject(name)
  Sim.getDataBlockSet():addObject(data)
  return data
end

local function pick(group)
  local r = random()
  for _, plant in ipairs(group) do
    r = r - plant.share
    if r <= 0 then return plant end
  end
  return group[1]
end

-- The world editor asks for this after it has changed a forest
local function redraw()
  pcall(function() worldEditorCppApi.rebuildForestManagerInstanceData() end)
end

-- Everything that must stay free: roads, rivers, vehicles, spawn points.
local function buildMask()
  local mask = {}
  local function disc(x, y, r)
    local reach = r + MASK / 2
    for cx = floor((x - r) / MASK), floor((x + r) / MASK) do
      for cy = floor((y - r) / MASK), floor((y + r) / MASK) do
        local dx, dy = (cx + 0.5) * MASK - x, (cy + 0.5) * MASK - y
        if dx * dx + dy * dy <= reach * reach then mask[cx * 65536 + cy] = true end
      end
    end
  end
  for _, road in ipairs(objectsOf('DecalRoad')) do
    util.walkRoad(road, MASK, function(x, y, half)
      if half >= 1 then disc(x, y, half + ROAD_MARGIN) end -- thinner ones are lines and cracks
    end)
    pace()
  end
  for _, class in ipairs({ 'River', 'MeshRoad' }) do
    for _, line in ipairs(objectsOf(class)) do
      local px, py
      for i = 0, line:getNodeCount() - 1 do
        local p, r = line:getNodePosition(i), line:getNodeWidth(i) / 2 + ROAD_MARGIN
        util.walkLine(px, py, p.x, p.y, MASK, function(x, y) disc(x, y, r) end)
        px, py = p.x, p.y
      end
      pace()
    end
  end
  for _, list in ipairs({ getAllVehicles(), objectsOf('SpawnSphere') }) do
    for _, obj in ipairs(list) do
      local p = obj:getPosition()
      disc(p.x, p.y, PARKING)
    end
  end
  return mask
end

local function waterLevels()
  local seas, lakes = {}, {}
  for _, obj in ipairs(objectsOf('WaterPlane')) do seas[#seas + 1] = obj:getPosition().z end
  for _, obj in ipairs(objectsOf('WaterBlock')) do
    local box = obj:getWorldBox()
    local lo, hi = box.minExtents, box.maxExtents
    lakes[#lakes + 1] = { lo.x, lo.y, hi.x, hi.y, hi.z }
  end
  return function(x, y, z)
    for _, sea in ipairs(seas) do if z < sea + 0.3 then return true end end
    for _, l in ipairs(lakes) do
      if x > l[1] and y > l[2] and x < l[3] and y < l[4] and z < l[5] + 0.3 then return true end
    end
    return false
  end
end

-- Takes the map's own trees and bushes out of its forests.
local function takeOldPlants()
  local groups = {}
  for _, forest in ipairs(objectsOf('Forest')) do
    if forest:getName() ~= FOREST then
      local id, data, found = forest:getId(), forest:getData(), {}
      local items = data:getItems()
      for _, item in ipairs(items) do
        local shape = tostring(item:getData():getShapeFile())
        if groups[shape] == nil then groups[shape] = M.replacement(shape) or false end
        if groups[shape] then
          local p = item:getPosition()
          found[#found + 1] = { forest = id, item = item, group = groups[shape], x = p.x, y = p.y, z = p.z }
        end
        pace()
      end
      for _, f in ipairs(found) do
        data:removeItem(f.item)
        swapped[#swapped + 1] = f
        M.taken = M.taken + 1
        changed()
      end
      local left = #data:getItems() - (#items - #found)
      if left > 0 then
        log('W', TAG, left .. ' of ' .. #found .. ' old trees could not be taken out')
        M.taken = M.taken - left
        if left == #found then -- none went, so none must be put back or replaced
          for _ = 1, left do swapped[#swapped] = nil end
        end
      end
    end
  end
  redraw()
end

-- Where old plants stood, by tile, at most `limit` of them
local function oldSpots(limit)
  local tiles, keep = {}, math.min(1, limit / math.max(1, #swapped))
  for _, f in ipairs(swapped) do
    if random() < keep then
      local k = key(f.x, f.y, TILE)
      tiles[k] = tiles[k] or {}
      table.insert(tiles[k], f)
    end
  end
  return tiles
end

local function ourForest()
  local forest = scenetree.findObject(FOREST)
  if not forest then
    forest = createObject('Forest')
    forest.canSave = false
    forest:registerObject(FOREST)
    scenetree.MissionGroup:addObject(forest)
  end
  return forest
end

-- opts: level 1-3, kinds = { [terrain material index] = chance to plant there }
local function grow(opts)
  loadMaterials()
  local terrain = core_terrain.getTerrain()
  local level = LEVELS[opts.level]
  local mask, underWater = buildMask(), waterLevels()
  local old = oldSpots(level.max)

  local minX, minY, maxX, maxY = 0, 0, 0, 0
  if terrain then
    local box = terrain:getWorldBox()
    minX, minY, maxX, maxY = box.minExtents.x, box.minExtents.y, box.maxExtents.x, box.maxExtents.y
  end
  local step = math.max(level.step, sqrt((maxX - minX) * (maxY - minY) / level.max))

  -- nearest tiles first
  local eye = core_camera.getPosition()
  local order, known = {}, {}
  local function addTile(tx, ty)
    local k = tx * 65536 + ty
    if known[k] then return end
    known[k] = true
    order[#order + 1] = { key = k, x = tx, y = ty,
      d = ((tx + 0.5) * TILE - eye.x) ^ 2 + ((ty + 0.5) * TILE - eye.y) ^ 2 }
  end
  if terrain then
    for tx = floor(minX / TILE), floor((maxX - 1) / TILE) do
      for ty = floor(minY / TILE), floor((maxY - 1) / TILE) do addTile(tx, ty) end
    end
  end
  for _, list in pairs(old) do addTile(floor(list[1].x / TILE), floor(list[1].y / TILE)) end
  table.sort(order, function(a, b) return a.d < b.d end)

  local at, above, down, turn, matrix = vec3(0, 0, 0), vec3(0, 0, 0), vec3(0, 0, -1), vec3(0, 0, 0), MatrixF(true)

  -- Ground height at a spot where a plant may stand, else nil
  local function ground(x, y)
    if mask[key(x, y, MASK)] then return nil end
    at:set(x, y, 0)
    local chance = opts.kinds[terrain:getMaterialIdxWs(at)]
    -- groves and clearings instead of an even sprinkle
    local grove = 0.65 + 0.35 * sin(x * 0.021 + 2 * sin(y * 0.013)) * sin(y * 0.024 + 1.7)
    if not chance or random() > chance * grove then return nil end
    local z = terrain:getHeight(at)
    if not z or underWater(x, y, z) then return nil end
    at:set(x + 2, y, 0)
    local dx = (terrain:getHeight(at) or z) - z
    at:set(x, y + 2, 0)
    local dy = (terrain:getHeight(at) or z) - z
    if sqrt(dx * dx + dy * dy) / 2 > MAX_SLOPE then return nil end
    above:set(x, y, z + 60)
    if castRayStatic(above, down, 60) < 59 then return nil end -- a building, bridge or rock stands here
    return z
  end

  local loadedShapes = {}
  for _, tile in ipairs(order) do
    seed = (tile.x * 7349 + tile.y * 9151) % 2147483646 + 1
    local spots, taken = {}, {}
    local function claim(x, y)
      local k = key(x, y, SPACING)
      if taken[k] then return false end
      taken[k] = true
      return true
    end
    for _, f in ipairs(old[tile.key] or {}) do
      if claim(f.x, f.y) then spots[#spots + 1] = { f.x, f.y, f.z, f.group } end
    end
    -- the grid runs through the whole map, not tile by tile, so no seams show
    for gx = math.ceil(tile.x * TILE / step), math.ceil((tile.x + 1) * TILE / step) - 1 do
      for gy = math.ceil(tile.y * TILE / step), math.ceil((tile.y + 1) * TILE / step) - 1 do
        local x, y = (gx + random() * 0.9 - 0.45) * step, (gy + random() * 0.9 - 0.45) * step
        local group = random() < 0.55 and 'tree' or 'bush'
        if x > minX + 3 and y > minY + 3 and x < maxX - 3 and y < maxY - 3 then
          local z = ground(x, y)
          if z and claim(x, y) then spots[#spots + 1] = { x, y, z, group } end
        end
        pace()
      end
    end

    if #spots > 0 then
      local data = ourForest():getData()
      for _, s in ipairs(spots) do
        local group = PLANTS[s[4]]
        local plant = pick(group)
        turn:set(0, 0, random() * 2 * math.pi)
        matrix:setFromEuler(turn)
        at:set(s[1], s[2], s[3] - 0.15)
        matrix:setPosition(at)
        made[#made + 1] = data:createNewItem(itemType(plant, group), matrix, 0.8 + random() * 0.45)
        M.planted = M.planted + 1
        if not loadedShapes[plant.shape] then
          loadedShapes[plant.shape] = true
          if not hurry then coroutine.yield() end -- the first plant of a shape loads its mesh
        else
          changed()
        end
      end
    end
  end
  be:reloadCollision() -- only now can a car hit the new trunks
end

-- Both ways back can be broken off and started again at any time.
-- The emptied Forest stays and is used again: deleting one whose trunks still collide can hang the game.
local function removePalms()
  local any = #made > 0
  local forest = scenetree.findObject(FOREST)
  local data = forest and forest:getData()
  while #made > 0 do
    local item = table.remove(made)
    if data then data:removeItem(item) end
    changed()
  end
  M.planted = 0
  if any then
    redraw()
    if not hurry then be:reloadCollision() end
  end
end

local function putOldPlantsBack()
  local any = #swapped > 0
  while #swapped > 0 do
    local s = table.remove(swapped)
    local forest = scenetree.findObjectById(s.forest)
    if forest then forest:getData():addItem(s.item) end
    changed()
  end
  M.taken = 0
  if any then
    redraw()
    if not hurry then be:reloadCollision() end
  end
end

-- Puts work at the end of the list. Work it makes pointless is dropped, also when it is half done.
local function add(kind, drops, work)
  for i = #tasks, 1, -1 do
    if tasks[i].kind == kind or tasks[i].kind == drops then table.remove(tasks, i) end
  end
  tasks[#tasks + 1] = { kind = kind, co = coroutine.create(work) }
  M.busy = true
end

function M.takeOld() add('take', 'putBack', takeOldPlants) end
function M.putBack() add('putBack', 'take', putOldPlantsBack) end
function M.clear() add('clear', 'grow', removePalms) end
function M.grow(opts)
  add('grow', 'clear', function()
    removePalms()
    grow(opts)
  end)
end

-- Runs a slice of the work. Returns the error if it failed.
function M.update()
  local task = tasks[1]
  if not task then return nil end
  frameStart = clock()
  local ok, err = coroutine.resume(task.co)
  if not ok or coroutine.status(task.co) == 'dead' then
    table.remove(tasks, 1)
    M.busy = #tasks > 0
  end
  return not ok and tostring(err) or nil
end

-- Takes everything back at once, because the level or the Lua state goes away.
function M.leave()
  tasks, hurry = {}, true
  M.clear()
  M.putBack()
  while M.busy do
    local err = M.update()
    if err then log('E', TAG, 'jungle: ' .. err) end
  end
  hurry = false
end

function M.onLevelEnd() materialsLoaded = false end

return M
