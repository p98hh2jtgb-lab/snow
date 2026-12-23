-- Endless Summer, the jungle: palms and tropical bushes over the whole map, in autumn a yellow forest.
--
-- The plants are the game's own, from Jungle Rock Island, used by path, in autumn from East Coast USA (autumn.lua). They stand in the map's own Forest object
-- and leave it before the map is saved. Not in one of our own: a new Forest seems to load all trees of the map from
-- its files. In 0.5 that left the old trees standing twice, so one of each was still there when they were taken out.
-- (Up to 0.3 there were 64 and more such Forests: 1 FPS and no video memory left.) The map's own trees and bushes
-- are taken out while the jungle is on and put back afterwards.
--
-- All of it runs in a coroutine that uses a few milliseconds per frame, nearest tiles first.

local util = require('ge/extensions/endlessSummer/util')
local autumn = require('ge/extensions/endlessSummer/autumn')
local hasAny, objectsOf = util.hasAny, util.objectsOf
local floor, sqrt, sin = math.floor, math.sqrt, math.sin

-- left: what stands although it may be a tree, { name, count }
-- loading: the last frame loaded a shape, which can take a second or two
local M = { planted = 0, taken = 0, busy = false, loading = false, left = {} }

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

local TREE_WIND = { radius = 0.5, windScale = 0.4, trunkBendScale = 0.02, branchAmp = 0.1, detailAmp = 0.2, detailFreq = 0.3 }

-- share: how often a plant is picked within its group. Few shapes, because each brings its own textures.
-- palm_short is left out: two of its leaf materials are missing in the game.
local SUMMER = {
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
-- kind and colour: see autumn.lua. 8 to 18 m high, the bushes 2.5 to 3.5 m. Two thirds are yellow.
local AUTUMN = {
  tree = {
    { shape = 'tree_aspen_small_c', kind = 'aspen', colour = 'yellow', share = 0.22 },
    { shape = 'tree_aspen_forest_b', kind = 'aspen', colour = 'yellow', share = 0.14 },
    { shape = 'tree_beech_small_c', kind = 'beech', colour = 'gold', share = 0.18 },
    { shape = 'tree_beech_large_c', kind = 'beech', colour = 'amber', share = 0.12 },
    { shape = 'tree_oak_sml_b', kind = 'oak', colour = 'gold', share = 0.16 },
    { shape = 'tree_oak_large_a', kind = 'oak', colour = 'rust', share = 0.10 },
    { shape = 'tree_oak_large_c', kind = 'oak', colour = 'amber', share = 0.08 },
    solid = true, wind = TREE_WIND, sink = 0.3,
  },
  bush = {
    { shape = 'tree_aspen_bush_b', kind = 'aspen', colour = 'yellow', share = 0.45 },
    { shape = 'tree_beech_bush_b', kind = 'beech', colour = 'gold', share = 0.35 },
    { shape = 'tree_oak_bush_c', kind = 'oak', colour = 'red', share = 0.20 },
    solid = false, wind = BUSH_WIND,
  },
}

local tasks = {}             -- the work to do, in order: { kind, co = coroutine }
local frameStart = 0
local swapped = {}           -- the map's own plants we took out: { forest = id, item } or { static = id, collision }
local made = {}              -- our plants, items of the forest `home`
local home = nil             -- id
local hurry = false          -- no pauses: the level or the Lua state goes away
local materialsLoaded = false
local strip = nil            -- strip(x, y): nothing may stand here, see keepFree()
local cut = {}               -- what the map had there: { forest = id, item, group, x, y, z, shape }
local oldOut = false         -- the map's own trees are out or on the way out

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

-- What replaces a plant of the map: 'tree', 'bush', or nil to leave the thing alone.
local KEEP = { 'palm', 'tropical', 'grass' }                         -- anywhere in the path
local THINGS = { 'stump', 'fallen', 'log', 'branch', 'rock', 'stone', 'boulder', 'cliff', 'fence', 'house', 'cabin',
  'sign', 'pole', 'post', 'rail', 'wall', 'light', 'lamp', 'barrier', 'tower', 'bridge', 'bench', 'plank', 'crate',
  'building', 'stake', 'guard', 'cable', 'wire', 'pipe', 'flag' }    -- in the name of the file
local BUSH = { 'bush', 'shrub', 'sage', 'fern', 'cactus', 'yucca', 'hedge' }
local TREE = { 'tree', 'pine', 'spruce', 'conifer', 'juniper', 'douglas', 'ponderosa', 'redwood', 'sequoia', 'hemlock',
  'cypress', 'cedar', 'aspen', 'birch', 'beech', 'maple', 'poplar', 'willow', 'eucalypt', 'acacia', 'cottonwood', 'mesquite' }
local SHORT = { fir = true, firs = true, oak = true, oaks = true, ash = true, elm = true, larch = true, alder = true, olive = true }

-- shapeFile and name: of the item type. sways: it moves in the wind. height: in metres, or nil.
function M.replacement(shapeFile, name, sways, height)
  local path = shapeFile:lower():gsub('street', ''):gsub('alpine', ''):gsub('lodgepole', 'pine')
  if path:find('jungle_rock_island', 1, true) or path:find('/endlesssummer/', 1, true) then return nil end
  path = path:gsub('^/?levels/[^/]+/', '') -- the name of the map says nothing about the plant
  local file = path:match('[^/]*$')
  if hasAny(path, KEEP) or hasAny(file, THINGS) then return nil end
  if hasAny(file, BUSH) then return 'bush' end
  path = path .. ' ' .. (name or ''):lower()
  local tree = hasAny(path, TREE)
  for word in path:gmatch('%a+') do tree = tree or SHORT[word] end
  -- not every tree says so in its name, but only plants move in the wind
  if tree then return height and height < 2 and 'bush' or 'tree' end
  if sways then return height and height < 4 and 'bush' or 'tree' end
  return nil
end

local function loadPalms()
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
  local name = ITEM_PREFIX .. plant.shape:match('[^/]+$') .. (plant.colour and '_' .. plant.colour or '')
  local data = scenetree.findObject(name)
  if data then return data end
  data = worldEditorCppApi and worldEditorCppApi.createObject('TSForestItemData') or createObject('TSForestItemData')
  data:setField('shapeFile', 0, plant.colour and autumn.shapeFile(plant) or SHAPES .. plant.shape .. '.dae')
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

local function call(obj, method) -- nil when the game does not know the method
  local ok, value = pcall(function() return obj[method](obj) end)
  return ok and value or nil
end

local function heightOf(box) return box and box.maxExtents.z - box.minExtents.z or nil end

local function fileName(shape) return (shape:match('[^/]*$'):gsub('%.%w+$', '')) end

-- What the mod makes of a shape: { group, left = how many tall ones stay }
local function judge(shape, data, item)
  local height = heightOf(call(item, 'getObjBox'))
  local sways = false
  for _, name in ipairs({ 'trunkBendScale', 'branchAmp' }) do sways = sways or (tonumber(util.field(data, name)) or 0) > 0 end
  local kind = { group = M.replacement(shape, tostring(call(data, 'getName') or ''), sways, height), left = 0 }
  kind.tall = not kind.group and (height or 0) >= 5 and not hasAny(shape:lower(), KEEP) and not hasAny(fileName(shape):lower(), THINGS)
  return kind
end

local function place(f) return string.format('%s %.3f %.3f %.3f', f.shape, f.x, f.y, f.z) end

-- Takes the map's own trees and bushes out of one of its forests. Returns how many would not go.
local function takeForest(forest, kinds)
  local id, data = forest:getId(), forest:getData()
  local function plants(count)
    local found = {}
    for _, item in ipairs(data:getItems()) do
      local itemData = item:getData()
      local shape = tostring(itemData:getShapeFile())
      local ours = tostring(call(itemData, 'getName') or ''):find(ITEM_PREFIX, 1, true) -- a green tree can have the map's shape
      local kind = ours and {} or kinds[shape]
      if not kind then
        kind = judge(shape, itemData, item)
        kinds[shape] = kind
      end
      if kind.group then
        local p = item:getPosition()
        found[#found + 1] = { forest = id, item = item, shape = shape, group = kind.group, x = p.x, y = p.y, z = p.z }
      elseif count and kind.tall then
        kind.left = kind.left + 1
      end
      pace()
    end
    return found
  end

  local found = plants(true)
  for _ = 1, 3 do
    if #found == 0 then break end
    for _, f in ipairs(found) do
      data:removeItem(f.item)
      swapped[#swapped + 1] = f -- at once, so that it comes back even when this work is broken off
      M.taken = M.taken + 1
      changed()
    end
    local still = plants(false)
    if #still > 0 then -- they are still in the forest, so they must not be put back or replaced
      local there, gone = {}, {}
      for _, f in ipairs(still) do there[place(f)] = true end
      for _, f in ipairs(swapped) do
        if f.forest ~= id or not there[place(f)] then gone[#gone + 1] = f end
      end
      swapped, M.taken = gone, #gone
      if #still >= #found then return #still end
    end
    found = still
  end
  return #found
end

-- Trees that are single objects instead of forest items are hidden.
local function takeStatics()
  for _, obj in ipairs(objectsOf('TSStatic')) do
    local shape = util.field(obj, 'shapeName')
    local box = call(obj, 'getWorldBox')
    -- wider ones are painted backdrops with a whole row of trees
    local wide = box and math.max(box.maxExtents.x - box.minExtents.x, box.maxExtents.y - box.minExtents.y) > 40
    local group = shape ~= '' and not wide and not call(obj, 'isHidden') and M.replacement(shape, nil, false, heightOf(box))
    if group then
      local p = obj:getPosition()
      swapped[#swapped + 1] = { static = obj:getId(), collision = util.field(obj, 'collisionType'), group = group, x = p.x, y = p.y, z = p.z }
      obj:setHidden(true)
      obj:setField('collisionType', 0, 'None')
      M.taken = M.taken + 1
    end
    pace()
  end
end

local function takeOldPlants()
  local kinds, stuck = {}, 0
  M.left = {}
  for _, forest in ipairs(objectsOf('Forest')) do
    stuck = stuck + takeForest(forest, kinds)
  end
  takeStatics()
  redraw()
  if stuck > 0 then
    log('W', TAG, stuck .. ' old trees could not be taken out')
    M.left[1] = { name = 'stuck', count = stuck }
  end
  -- tall things this mod does not know, for the panel: a tree among them has an unusual name
  local tall = {}
  for shape, kind in pairs(kinds) do
    if kind.left > 0 then tall[#tall + 1] = { name = fileName(shape), count = kind.left, shape = shape } end
  end
  table.sort(tall, function(a, b)
    if a.count ~= b.count then return a.count > b.count end
    return a.shape < b.shape
  end)
  for i, t in ipairs(tall) do
    log('I', TAG, 'left standing: ' .. t.count .. ' x ' .. t.shape)
    if i <= 3 then M.left[#M.left + 1] = { name = t.name, count = t.count } end
  end
end

-- Where old plants stood, by tile, at most `limit` of them. Trees come first, a palm counts more than a bush.
local function oldSpots(limit)
  local tiles, sum = {}, { tree = 0, bush = 0 }
  for _, f in ipairs(swapped) do sum[f.group] = sum[f.group] + 1 end
  local trees = math.min(sum.tree, math.max(limit * 0.75, limit - sum.bush))
  local keep = { tree = trees / math.max(1, sum.tree), bush = (limit - trees) / math.max(1, sum.bush) }
  for _, f in ipairs(swapped) do
    if random() < keep[f.group] then
      local k = key(f.x, f.y, TILE)
      tiles[k] = tiles[k] or {}
      table.insert(tiles[k], f)
    end
  end
  return tiles
end

-- The forest to plant in: the map's own, or a new one when it has none
local function findHome()
  local forest = home and scenetree.findObjectById(home) or objectsOf('Forest')[1]
  if not forest then
    forest = createObject('Forest')
    forest.canSave = false
    forest:registerObject(FOREST)
    scenetree.MissionGroup:addObject(forest)
    local data = forest:getData()
    for _, item in ipairs(data:getItems()) do -- what it brought along is not on the map
      data:removeItem(item)
      changed()
    end
  end
  home = forest:getId()
  return forest:getData()
end

-- opts: level 1-3, autumn, kinds = { [terrain material index] = chance to plant there }
local function grow(opts)
  local plants = opts.autumn and AUTUMN or SUMMER
  if opts.autumn then
    local all = {}
    for _, group in pairs(plants) do for _, plant in ipairs(group) do all[#all + 1] = plant end end
    autumn.load(all, pace)
  else
    loadPalms()
  end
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
    if mask[key(x, y, MASK)] or strip and strip(x, y) then return nil end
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
      if not (strip and strip(f.x, f.y)) and claim(f.x, f.y) then spots[#spots + 1] = { f.x, f.y, f.z, f.group } end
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
      local data = findHome()
      for _, s in ipairs(spots) do
        local group = plants[s[4]]
        local plant = pick(group)
        turn:set(0, 0, random() * 2 * math.pi)
        matrix:setFromEuler(turn)
        at:set(s[1], s[2], s[3] - (group.sink or 0.15)) -- so that no root hangs in the air on a slope
        matrix:setPosition(at)
        made[#made + 1] = data:createNewItem(itemType(plant, group), matrix, 0.8 + random() * 0.45)
        M.planted = M.planted + 1
        if not loadedShapes[plant.shape] then
          loadedShapes[plant.shape] = true
          M.loading = true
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
-- A Forest of our own stays: deleting one whose trunks still collide can hang the game.
local function removePalms()
  local any = #made > 0
  local forest = home and scenetree.findObjectById(home)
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
    local obj = scenetree.findObjectById(s.static or s.forest)
    if obj and s.static then
      obj:setHidden(false)
      obj:setField('collisionType', 0, s.collision)
    elseif obj then
      obj:getData():addItem(s.item)
    end
    changed()
  end
  M.taken, M.left = 0, {}
  if any then
    redraw()
    if not hurry then be:reloadCollision() end
  end
end

-- Everything that comes from a forest leaves the strip, also rocks. Ours for good, the map's own comes back later.
local function giveBack(keep)
  local back = false
  for i = #cut, 1, -1 do
    local c = cut[i]
    if not keep(c.x, c.y) then
      cut[i] = cut[#cut]
      cut[#cut] = nil
      local forest = scenetree.findObjectById(c.forest)
      if forest and oldOut and c.group then -- the jungle stands in its place
        swapped[#swapped + 1] = c
        M.taken = M.taken + 1
      elseif forest then
        forest:getData():addItem(c.item)
        back = true
      end
      changed()
    end
  end
  return back
end

local function clearStrip()
  if not strip then return end
  local any = giveBack(strip)
  local forest = home and scenetree.findObjectById(home)
  local data = forest and forest:getData()
  for i = #made, 1, -1 do
    local p = made[i]:getPosition()
    if strip(p.x, p.y) then
      if data then data:removeItem(made[i]) end
      made[i] = made[#made]
      made[#made] = nil
      M.planted, any = M.planted - 1, true
      changed()
    end
    pace()
  end
  for _, wood in ipairs(objectsOf('Forest')) do
    local id, items = wood:getId(), wood:getData()
    for round = 1, 2 do -- the second time finds what would not go
      for _, item in ipairs(items:getItems()) do
        local p = item:getPosition()
        local itemData = strip(p.x, p.y) and item:getData()
        if itemData and not tostring(call(itemData, 'getName') or ''):find(ITEM_PREFIX, 1, true) then
          local shape = tostring(itemData:getShapeFile())
          local c = { forest = id, item = item, shape = shape, group = judge(shape, itemData, item).group, x = p.x, y = p.y, z = p.z }
          if round == 1 then
            items:removeItem(item)
            cut[#cut + 1], any = c, true
            changed()
          else
            for i = #cut, 1, -1 do if place(cut[i]) == place(c) then table.remove(cut, i) end end
          end
        end
        pace()
      end
    end
  end
  if any then
    redraw()
    if not hurry then be:reloadCollision() end
  end
end

local function restoreStrip()
  if giveBack(function() return false end) then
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

function M.takeOld()
  oldOut = true
  add('take', 'putBack', takeOldPlants)
end
function M.putBack()
  oldOut = false
  add('putBack', 'take', putOldPlantsBack)
  if strip then add('strip', 'restore', clearStrip) end -- some of them may stand there
end
-- test(x, y): no plant and no other thing of a forest may stand there, for the jump
function M.keepFree(test)
  strip = test
  add('strip', 'restore', clearStrip)
end
function M.release()
  strip = nil
  add('restore', 'strip', restoreStrip)
end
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
  frameStart, M.loading = clock(), false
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
  M.release()
  M.putBack()
  while M.busy do
    local err = M.update()
    if err then log('E', TAG, 'jungle: ' .. err) end
  end
  hurry = false
end

function M.onLevelEnd()
  materialsLoaded, home = false, nil
  autumn.onLevelEnd()
end

return M
