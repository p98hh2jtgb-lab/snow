-- Endless Roads: remembers the bridges the player put on a map with the World Editor, and puts them back when they are gone.
--
-- What the World Editor saves lies in levels/ of the user folder, and "Clear Cache" moves that away. The folder settings/ stays.
-- So whatever the car stands on, high over the ground, is written down there: the whole object as the editor itself saves it, with
-- its exact place. When the map starts and nothing of that kind stands on that spot, it is made again. What is still there is left
-- alone, so nothing ever stands twice.

local util = require('ge/extensions/endlessRoads/util')
local abs, max = math.abs, math.max

local M = {
  count = 0,      -- pieces remembered on this map
  restored = 0,   -- of these put back when the map started
  problem = nil,  -- why one could not be put back, for the panel
  changed = false, -- the panel has to know
}

local FILE = 'settings/endlessRoads_bridges.json'
local BEFORE = 'settings/endlessSummer_bridges.json' -- from the time when both were one mod
local EVERY = 0.5            -- seconds between two looks under the car
local HIGH = 1               -- metres above the ground, below that it is a ramp or a road
local SMALLEST, LARGEST = 8, 2500 -- metres, the longer side of a piece
local NEIGHBOURS = 60        -- pieces that touch it and come from the same folder are remembered with it, at most so many
local SPOT = 0.3             -- metres: closer than this it is the same piece
local SLICE = 0.002          -- seconds per frame while the map is searched

local clock = os.clockhp or os.clock
local maps                   -- level -> list of pieces, as in the file
local live = {}              -- piece -> id of its object on this map
local job, sliceEnd, wait = nil, 0, 0
local fruitless              -- where the last search found nothing: { x, y, time }

local function pieces()
  if not maps then
    local file = jsonReadFile(FILE) or jsonReadFile(BEFORE)
    maps = type(file) == 'table' and type(file.maps) == 'table' and file.maps or {}
  end
  local level = getMissionFilename()
  local list = maps[level]
  if type(list) ~= 'table' then
    list = {}
    maps[level] = list
  end
  return list
end

local function save()
  local file = { version = 1, maps = {} }
  for level, list in pairs(maps) do if #list > 0 then file.maps[level] = list end end
  jsonWriteFile(FILE, file, true)
end

local function tell()
  M.count, M.changed = #pieces(), true
end

local function fileOf(obj, class) return util.field(obj, class == 'Prefab' and 'filename' or 'shapeName') end
local function bare(file) return (tostring(file):lower():gsub('^/', ''):gsub('%.c?dae$', '')) end

-- Everything that is needed to make an object again
local function describe(obj)
  local class, p = obj:getClassName(), obj:getPosition()
  local e = { class = class, file = fileOf(obj, class), x = p.x, y = p.y, z = p.z, json = obj:serialize(false, -1) }
  pcall(function() -- only for the case that the game does not take its own text back
    local q, s = quat(obj:getRotation()), obj:getScale()
    e.rot, e.scale = { q.x, q.y, q.z, q.w }, { s.x, s.y, s.z }
  end)
  return e
end

local function isSame(obj, e)
  local p = obj:getPosition()
  return abs(p.x - e.x) < SPOT and abs(p.y - e.y) < SPOT and abs(p.z - e.z) < SPOT and bare(fileOf(obj, e.class)) == bare(e.file)
end

-- Remembering ---------------------------------------------------------------------------------

local function inside(b, x, y, z)
  local lo, hi = b.minExtents, b.maxExtents
  return x > lo.x and x < hi.x and y > lo.y and y < hi.y and z > lo.z - 0.3 and z < hi.z + 0.3
end

local function touch(a, b)
  return a.minExtents.x < b.maxExtents.x + 0.5 and b.minExtents.x < a.maxExtents.x + 0.5
    and a.minExtents.y < b.maxExtents.y + 0.5 and b.minExtents.y < a.maxExtents.y + 0.5
    and a.minExtents.z < b.maxExtents.z + 0.5 and b.minExtents.z < a.maxExtents.z + 0.5
end

-- The game takes the box away together with its object
local function copyBox(b)
  local lo, hi = b.minExtents, b.maxExtents
  return { minExtents = { x = lo.x, y = lo.y, z = lo.z }, maxExtents = { x = hi.x, y = hi.y, z = hi.z } }
end
local NOTHING = { minExtents = { x = 0, y = 0, z = 0 }, maxExtents = { x = 0, y = 0, z = 0 } }

local function pace()
  if clock() > sliceEnd then coroutine.yield() end
end

-- Finds what lies under this point and what belongs to it
local function search(x, y, z)
  local found, all, ids = {}, {}, {}
  for _, obj in ipairs(util.objectsOf('TSStatic')) do ids[#ids + 1] = obj:getId() end
  for _, id in ipairs(ids) do -- it runs over several frames, and an object can go in the meantime: its box is read at once and copied
    local obj = scenetree.findObjectById(id)
    local b = obj and copyBox(obj:getWorldBox()) or NOTHING
    local size = max(b.maxExtents.x - b.minExtents.x, b.maxExtents.y - b.minExtents.y)
    if size > 0.5 and size < LARGEST then
      local one = { id = id, box = b, folder = bare(util.field(obj, 'shapeName')):match('^(.*)/') or '' }
      all[#all + 1] = one
      if size >= SMALLEST and inside(b, x, y, z) then found[#found + 1] = one one.taken = true end
    end
    pace()
  end
  -- from piece to piece
  local i, most = 1, #found + NEIGHBOURS
  while found[i] and #found < most do
    for _, one in ipairs(all) do
      if not one.taken and one.folder == found[i].folder and #found < most and touch(one.box, found[i].box) then
        found[#found + 1] = one
        one.taken = true
      end
    end
    pace()
    i = i + 1
  end

  local list, have, added = pieces(), {}, 0
  for _, e in ipairs(list) do if live[e] then have[live[e]] = true end end
  for _, one in ipairs(found) do
    local obj = scenetree.findObjectById(one.id)
    local prefab = obj and Prefab and Prefab.getPrefabByChild(obj)
    if prefab then obj = scenetree.findObjectById(prefab:getId()) end -- it comes back as a whole
    local id = obj and obj:getId()
    if id and not have[id] then
      have[id] = true
      local ok, e = pcall(describe, obj)
      if ok and type(e.json) == 'string' then
        list[#list + 1] = e
        live[e] = id
        added = added + 1
      end
    end
  end
  if added == 0 then
    fruitless = { x, y, clock() }
    return
  end
  save()
  tell()
  log('I', 'endlessRoads', string.format('placed bridges: %d pieces more, now %d on this map', added, #list))
end

-- Is the car on something that is written down already?
local function known(x, y, z)
  for _, e in ipairs(pieces()) do
    local obj = live[e] and scenetree.findObjectById(live[e])
    if obj and e.class ~= 'Prefab' and inside(obj:getWorldBox(), x, y, z) then return true end
  end
  return false
end

local from, DOWN = vec3(0, 0, 0), vec3(0, 0, -1)

function M.update(dt)
  if job then
    sliceEnd = clock() + SLICE
    local ok, err = coroutine.resume(job)
    if not ok then job = nil error(err, 0) end
    if coroutine.status(job) == 'dead' then job = nil end
    return
  end
  wait = wait - dt
  if wait > 0 then return end
  wait = EVERY
  local car = be:getPlayerVehicle(0)
  local p = car and car:getPosition()
  if not p then return end
  from:set(p.x, p.y, p.z + 1)
  local d = castRayStatic(from, DOWN, 4)
  if d >= 3.99 then return end
  local z = p.z + 1 - d
  local terrain = core_terrain.getTerrain()
  from:set(p.x, p.y, 0)
  local ground = terrain and terrain:getHeight(from)
  if ground and z - ground < HIGH then return end
  if known(p.x, p.y, z) then return end
  local since = fruitless and clock() - fruitless[3]
  if since and (since < 3 or since < 20 and (p.x - fruitless[1]) ^ 2 + (p.y - fruitless[2]) ^ 2 < 400) then return end
  local x, y = p.x, p.y
  job = coroutine.create(function() search(x, y, z) end)
end

-- Putting back --------------------------------------------------------------------------------

-- The game reads the materials of its own level only. A model from another map brings its own.
local function loadMaterials(file)
  local folder = file:match('^(.*/)')
  if not folder or file:find(getMissionFilename():match('^(.*/)') or '?', 1, true) then return end
  for _, path in ipairs(FS:findFiles(folder, '*materials.json', 0, true, false) or {}) do
    for name in pairs(jsonReadFile(path) or {}) do
      if not scenetree.findObject(name) then
        loadJsonMaterialsFile(path)
        break
      end
    end
  end
end

local function fromText(e)
  local t = jsonDecode(e.json)
  local name = t.name
  t.name, t.persistentId = nil, nil
  local id = Sim.deserializeObjectFromText(jsonEncode(t), true, true)
  local obj = id and scenetree.findObjectById(id)
  if obj and name then pcall(function() obj:setName(Sim.getUniqueName(name)) end) end
  return obj
end

-- As the asset browser of the editor makes it
local function byHand(e)
  if e.class ~= 'TSStatic' or not e.rot or not e.scale then return nil end
  local obj = createObject('TSStatic')
  obj:setField('shapeName', 0, e.file)
  obj.scale = vec3(e.scale[1], e.scale[2], e.scale[3])
  obj.useInstanceRenderData = true
  obj:setField('instanceColor', 0, '1 1 1 1')
  obj:setField('collisionType', 0, 'Collision Mesh')
  obj:setField('decalType', 0, 'Collision Mesh')
  obj:registerObject('')
  obj:setPosRot(e.x, e.y, e.z, e.rot[1], e.rot[2], e.rot[3], e.rot[4])
  return obj
end

local function make(e)
  if not FS:fileExists(e.file) and not FS:fileExists((e.file:gsub('%.dae$', '.cdae'))) then return nil end
  pcall(loadMaterials, e.file)
  local ok, obj = pcall(fromText, e)
  if not ok or not obj then
    if not ok then log('W', 'endlessRoads', 'placed bridges: ' .. tostring(obj)) end
    ok, obj = pcall(byHand, e)
  end
  if not ok or not obj then return nil end
  obj.canSave = true -- a "Save level" in the editor writes it into the map again
  scenetree.MissionGroup:addObject(obj)
  local p = obj:getPosition()
  if e.rot and max(abs(p.x - e.x), abs(p.y - e.y), abs(p.z - e.z)) > 0.002 then obj:setPosRot(e.x, e.y, e.z, e.rot[1], e.rot[2], e.rot[3], e.rot[4]) end
  return obj:getId()
end

-- When a map starts: what is still there is left alone, what is gone comes back
function M.restore()
  live, fruitless, job, wait = {}, nil, nil, 0
  local list = pieces()
  M.count, M.problem = #list, nil
  if #list == 0 then return end
  local there, lost = { TSStatic = util.objectsOf('TSStatic'), Prefab = util.objectsOf('Prefab') }, nil
  local taken = {}
  for _, e in ipairs(list) do
    for _, obj in ipairs(there[e.class] or {}) do
      local id = obj:getId()
      if not taken[id] and isSame(obj, e) then
        live[e], taken[id] = id, true
        break
      end
    end
    if not live[e] then
      live[e] = make(e)
      if live[e] then M.restored = M.restored + 1 else lost = lost or e.file end
    end
  end
  if M.restored > 0 then be:reloadCollision() end
  if lost then M.problem = 'A bridge you placed could not be put back, its model is not there: ' .. lost end
  log(lost and 'W' or 'I', 'endlessRoads', string.format('placed bridges: %d remembered, %d put back%s', #list, M.restored, lost and ', no model ' .. lost or ''))
  M.changed = true
end

-- The player may have moved or deleted some in the editor. deleted: what is gone is gone on purpose
function M.refresh(deleted)
  local list, out = pieces(), {}
  if #list == 0 then return end
  for _, e in ipairs(list) do
    local id = live[e]
    local obj = id and scenetree.findObjectById(id)
    if obj then
      local ok, now = pcall(describe, obj)
      if ok and type(now.json) == 'string' then
        live[e], live[now] = nil, id
        e = now
      end
      out[#out + 1] = e
    elseif not id or not deleted then
      out[#out + 1] = e
    end
  end
  maps[getMissionFilename()] = out
  save()
  tell()
end

-- The objects that are ours, { [id] = true }
function M.ids()
  local ids = {}
  for _, id in pairs(live) do ids[id] = true end
  return ids
end

-- The button in the panel. What stands stays.
function M.forget()
  pieces()
  maps[getMissionFilename()], live, fruitless, job = nil, {}, nil, nil
  M.restored, M.problem = 0, nil
  save()
  tell()
end

function M.forgetLevel()
  live, fruitless, job, wait = {}, nil, nil, 0
  M.count, M.restored, M.problem = 0, 0, nil
end

return M
