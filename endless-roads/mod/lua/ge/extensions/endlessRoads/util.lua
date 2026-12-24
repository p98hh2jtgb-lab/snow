-- Small helpers shared by the parts of Endless Roads. (Endless Summer has the same ones, each mod works without the other.)

local M = {}

-- The physics of the game read all that is solid anew. They also take what only moves and should not be in the way, where it is right
-- then, and keep it there. So what moves gets out of the way first: before() is set by jump.lua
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

-- Calls fn(x, y, halfWidth) every `step` metres along a DecalRoad.
function M.walkRoad(road, step, fn)
  local px, py
  for i = 0, road:getEdgeCount() - 1 do
    local mid, left = road:getMiddleEdgePosition(i), road:getLeftEdgePosition(i)
    local half = math.sqrt((mid.x - left.x) ^ 2 + (mid.y - left.y) ^ 2)
    M.walkLine(px, py, mid.x, mid.y, step, function(x, y) fn(x, y, half) end)
    px, py = mid.x, mid.y
  end
end

-- Calls fn(x, y) from the first point (left out) to the second (included). Without a first point, only at the second.
function M.walkLine(ax, ay, bx, by, step, fn)
  if not ax then return fn(bx, by) end
  local n = math.max(1, math.ceil(math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2) / step))
  for k = 1, n do fn(ax + (bx - ax) * k / n, ay + (by - ay) * k / n) end
end

return M
