-- Endless Summer: takes the map's own houses, walls, fences and things off the ground below the jump, and puts them back.
--
-- They are only hidden and made to let a car through, nothing is deleted. What is as large as a hill, or carries the ground itself, stays.

local util = require('ge/extensions/endlessSummer/util')
local max, min = math.max, math.min

local M = { count = 0 }

local LARGE = 60   -- metres. What is longer is taken for a part of the landscape
local SMALL = 15   -- metres. What is shorter goes even where the map has no terrain below it
local STAYS = { 'cliff', 'canyon', 'terrain', 'landscape', 'tunnel', 'mountain', 'ground' }

local gone = {}    -- { id, collision, hidden }

local function low(terrain, x, y)
  local z = terrain and terrain:getHeight(vec3(x, y, 0))
  return z and z > -900 and z or nil
end

-- inside(x, y): whether that point is on the ground that is to be free. kept: { [id] = true }, objects that stay.
-- pause(): called after each object, the work may go on in the next frame. Returns how many went
function M.take(inside, terrain, kept, pause)
  local ids, taken, before = {}, {}, #gone
  for _, g in ipairs(gone) do taken[g.id] = true end
  for _, obj in ipairs(util.objectsOf('TSStatic')) do ids[#ids + 1] = obj:getId() end
  for _, id in ipairs(ids) do
    local obj = not taken[id] and not kept[id] and scenetree.findObjectById(id)
    local box = obj and obj:getWorldBox()
    if box then
      local lo, hi = box.minExtents, box.maxExtents
      local x, y, long = (lo.x + hi.x) / 2, (lo.y + hi.y) / 2, max(hi.x - lo.x, hi.y - lo.y)
      if long < LARGE and inside(x, y) and inside(lo.x, lo.y, true) and inside(hi.x, lo.y, true) and inside(lo.x, hi.y, true) and inside(hi.x, hi.y, true) then
        local z, shape = low(terrain, x, y), util.field(obj, 'shapeName'):lower()
        local stands = z and hi.z > z and lo.z < z + 25 and lo.z > z - 12 or not z and long < SMALL
        if stands and not shape:find('endlesssummer', 1, true) and not util.hasAny(shape, STAYS) and not (obj.hidden == true) then
          gone[#gone + 1] = { id = id, collision = util.field(obj, 'collisionType') }
          obj:setField('collisionType', 0, 'None')
          obj.hidden = true
          if obj.updateInstanceRenderData and obj.useInstanceRenderData then obj:updateInstanceRenderData() end
        end
      end
    end
    pause()
  end
  M.count = #gone
  return #gone - before
end

-- Puts them back. test(x, y): only those there, all without it. What was solid is solid again after be:reloadCollision(). Returns whether there was something
function M.back(test)
  local left, any = {}, false
  for _, g in ipairs(gone) do
    local obj = scenetree.findObjectById(g.id)
    local p = obj and test and obj:getPosition()
    if p and not test(p.x, p.y) then left[#left + 1] = g
    elseif obj then
      obj.hidden = false
      obj:setField('collisionType', 0, g.collision ~= '' and g.collision or 'Collision Mesh')
      if obj.updateInstanceRenderData and obj.useInstanceRenderData then obj:updateInstanceRenderData() end
      any = true
    end
  end
  gone, M.count = left, #left
  return any
end

-- The map goes away, and its objects with it
function M.forget() gone, M.count = {}, 0 end

return M
