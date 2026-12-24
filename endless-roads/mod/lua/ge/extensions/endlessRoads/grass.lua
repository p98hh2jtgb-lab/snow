-- Endless Roads: the grass and small plants on the ground, the GroundCover objects of the map and of Endless Summer.
--
-- The game grows them in a square round the camera and plants a new row of it each time the car has driven a few metres. So the cost, for
-- the graphics card and in every such moment, goes with the area. Here the square gets smaller while as much grows on each square metre as
-- before: near the car nothing changes, further away there is only the ground. While a land stands nothing grows at all.
--
-- Nobody else in this mod may write to a GroundCover, so that what the map had can always come back.

local util = require('ge/extensions/endlessRoads/util')
local max, min, floor = math.max, math.min, math.floor

local M = { count = 0 } -- how many of them were made smaller

local FIRST = 'endlessSummer_cover_1' -- Endless Summer grows all of its own at once, this is the first
local REACHES = { 32, 22 }            -- metres, for each level of the setting

local covers = {}               -- id -> what the map had, { maxElements, radius, dissolveRadius, shapeCullRadius }
local reach, bare = nil, false  -- metres, and does a land stand
local wait = 0

local FIELDS = { 'maxElements', 'radius', 'dissolveRadius', 'shapeCullRadius' }

-- The game may write a number in another way than it got it
local function same(a, b)
  local x, y = tonumber(a), tonumber(b)
  return a == b or x ~= nil and y ~= nil and math.abs(x - y) < 0.01
end

-- What a cover has to have now
local function wanted(old)
  local want = {}
  for name, value in pairs(old) do want[name] = value end
  local many, wide = tonumber(old.maxElements), tonumber(old.radius)
  if bare then
    want.maxElements = '0'
  elseif reach and many and many > 0 and wide and wide > reach then
    local share = reach / wide
    want.radius = tostring(reach)
    want.maxElements = tostring(max(1, floor(many * share * share)))
    want.dissolveRadius = tonumber(old.dissolveRadius) and string.format('%.1f', min(reach, old.dissolveRadius * share)) or old.dissolveRadius
    want.shapeCullRadius = tonumber(old.shapeCullRadius) and string.format('%.1f', old.shapeCullRadius * share) or old.shapeCullRadius
  end
  return want
end

-- search: also those that are new
local function update(search)
  if search then
    for _, cover in ipairs(util.objectsOf('GroundCover')) do
      local id = cover:getId()
      if not covers[id] then
        covers[id] = {}
        for _, name in ipairs(FIELDS) do covers[id][name] = util.field(cover, name) end
      end
    end
  end
  local any = false
  M.count = 0
  for id, old in pairs(covers) do
    local cover = scenetree.findObjectById(id)
    if cover then
      local want, changed = wanted(old), false
      for _, name in ipairs(FIELDS) do
        if not same(util.field(cover, name), want[name]) then
          cover:setField(name, 0, want[name])
          changed = true
        end
      end
      if want.radius ~= old.radius then M.count = M.count + 1 end
      if changed then
        cover:postApply()
        any = true
      end
    else
      covers[id] = nil
    end
  end
  if not bare and not reach then covers = {} end
  if any and flushGroundCoverGrids then flushGroundCoverGrids() end
end

-- level: 0 as it is, else a number in REACHES
function M.set(level)
  reach = REACHES[level]
  update(reach ~= nil)
end

-- A land comes or goes
function M.bare(on)
  if bare == on then return end
  bare = on
  update(on)
end

-- Every frame: is there new grass? A search through the whole map takes time, so without a land only one name is looked up
function M.watch(dt)
  if not bare and not reach then return end
  wait = wait - dt
  if wait > 0 then return end
  if bare then
    wait = 2
    return update(true)
  end
  wait = 0.2
  local first = scenetree.findObject(FIRST)
  if first and not covers[first:getId()] then update(true) end
end

return M
