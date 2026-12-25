-- Three Roads: maths and little helpers that do not know about roads.
local M = {}

--- The distance a number is outside a range.
-- @param value number
-- @param low number
-- @param high number
-- @return number 0 when inside, otherwise how far outside
function M.clamp(value, low, high)
  if value < low then return low - value end
  if value > high then return value - high end
  return 0
end

--- Pick the biggest of its arguments (not just two).
function M.max(...)
  local m = ...
  for i = 2, select('#', ...) do
    local v = select(i, ...)
    if v > m then m = v end
  end
  return m
end

--- Pick the smallest of its arguments (not just two).
function M.min(...)
  local m = ...
  for i = 2, select('#', ...) do
    local v = select(i, ...)
    if v < m then m = v end
  end
  return m
end

--- Round to whole metres or seconds.
function M.round(value)
  return math.floor(value + 0.5)
end

--- Read a number out of a table, with a fallback when it is missing or not a number.
function M.number(value, fallback)
  if type(value) == 'number' then return value end
  return fallback
end

--- A little list that keeps its keys and order, and remembers what it is full of.
function M.list()
  local keys = {}
  local set = {}
  function set.put(key, value)
    if not set[key] then keys[#keys + 1] = key end
    set[key] = value
  end
  function set.remove(key)
    if not set[key] then return end
    set[key] = nil
    for i = #keys, 1, -1 do
      if keys[i] == key then table.remove(keys, i) end
    end
  end
  function set.count() return #keys end
  function set.items() return keys, set end
  return set
end

--- A set of names with a prefix, so many mods can keep their objects apart.
function M.names(prefix)
  local used = {}
  function used.take(base)
    local name, n = base, 1
    while used[name] do
      n = n + 1
      name = base .. '_' .. n
    end
    used[name] = true
    return prefix .. name
  end
  function used.give(name)
    if name and name:find(prefix, 1, true) == 1 then used[name] = nil end
  end
  function used.count()
    local n = 0
    for _ in pairs(used) do n = n + 1 end
    return n
  end
  return used
end

--- Everything the game can be asked to do, so tests can put a small world in its place.
function M.engine()
  return {
    'castRayStatic', 'queueGameEngineLua', 'createObject', 'scenetree', 'getObjects',
    'getMissionFilename', 'getZoneObjects', 'log', 'ui_message', 'getObject', 'findObject',
    'setShadowsEnabled', 'setPostFX', 'getPhysicsTimestep', 'getSkyProbeSize',
    'getEnvProbeSize', 'getEnvProbeSizeX', 'getEnvProbeSizeY', 'getEnvProbeSizeZ',
    'isEditor', 'getEditorData', 'getEditorDataS', 'getEditorDataBool', 'getEditorDataVec3',
    'setEditorData', 'setEditorDataS', 'setEditorDataBool', 'setEditorDataVec3',
    'getEditorMode', 'setEditorMode', 'getEditorCamera', 'setEditorCamera',
  }
end

-- The physics of the game read all that is solid anew. They also take what only moves and should not be in the way, where it is
-- right then, and keep it there. So what moves gets out of the way first: before() is set by the parts that need it.
M.before = nil
function M.reload()
  if M.before then M.before() end
  be:reloadCollision()
end

function M.field(obj, name, index)
  local ok, value = pcall(function() return obj:getField(name, index or 0) end)
  return ok and value ~= nil and tostring(value) or ''
end

function M.hasAny(text, words)
  for _, word in ipairs(words) do
    if text:find(word, 1, true) then return true end
  end
  return false
end

-- pause: called after each object, for a search that runs over several frames
function M.objectsOf(class, pause)
  local out, seen = {}, {}
  for _, key in ipairs(scenetree.findClassObjects(class) or {}) do
    local obj = scenetree.findObject(key) or (tonumber(key) and scenetree.findObjectById(tonumber(key)))
    local id = obj and obj:getId()
    if id and not seen[id] then
      seen[id] = true
      out[#out + 1] = obj
    end
    if pause then pause() end
  end
  return out
end

--- The numbers that decide how big the track is allowed to get, shared by the three levels.
-- gap: metres to jump. run: metres of run-up at least. half: half the road's width.
-- chase: what follows the car. speed: metres per second it may do.
M.LEVELS = {
  { title = 'Easy', gap = 24, run = 130, land = 150, half = 7.0, chase = 'beach', speed = 13 },
  { title = 'Normal', gap = 44, run = 175, land = 190, half = 6.0, chase = 'wreck', speed = 17 },
  { title = 'Hard', gap = 76, run = 230, land = 240, half = 5.5, chase = 'boulder', speed = 22 },
}

--- The names the panel shows for each chaser.
M.CHASERS = { beach = 'Beach Ball', wreck = 'Wrecking Ball', boulder = 'Boulder' }

return M
