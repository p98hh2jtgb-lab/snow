-- Endless Summer, tyre tracks: the player's car presses a track into the green ground.
--
-- The game leaves marks on asphalt only. Here the two rear wheels draw DecalRoads, which lie on the terrain like the
-- map's own ones. A track is cut into short pieces, because the engine fits a whole piece to the ground again each
-- time it grows. The oldest pieces go when there are too many.

local util = require('ge/extensions/endlessSummer/util')
local sqrt, min, max = math.sqrt, math.min, math.max

local M = { pieces = 0 }

local MATERIAL = 'endlessSummer_tracks'
local MATERIAL_FILE = '/art/endlessSummer/tracks/main.materials.json'
local STEP = 1.5           -- metres between two points of a track
local JUMP = 10            -- metres, a wheel that moved further in one frame was teleported
local POINTS = 20          -- points per piece
local MAX_PIECES = 600     -- about 8 km of driving
local LOOK = 1             -- seconds between two looks at which car it is and where its wheels sit

local green = nil          -- terrain material index -> true, nil while switched off
local roads = nil          -- roads a car can drive on: { box, id, line = points of the middle, once needed }
local pieces, first = {}, 1 -- ids of our DecalRoads, the oldest at `first`
local car = nil            -- { id, wheels = { { a, b = axis nodes, width, low, road, points, x, y, ground } } }
local wait = 0

local function newPiece(width)
  local road = createObject('DecalRoad')
  for name, value in pairs({ material = MATERIAL, textureLength = '1.2', renderPriority = '8', drivability = '-1',
      improvedSpline = 'true', overObjects = 'false', distanceFade = '250 50', decalBias = '0.01' }) do
    road:setField(name, 0, value)
  end
  road.canSave = false
  road:registerObject('')
  scenetree.MissionGroup:addObject(road)
  pieces[#pieces + 1] = road:getId()
  M.pieces = M.pieces + 1
  if M.pieces > MAX_PIECES then
    local old = scenetree.findObjectById(pieces[first])
    if old then old:delete() end
    pieces[first] = nil
    first, M.pieces = first + 1, M.pieces - 1
  end
  return road:getId()
end

-- The rear wheel of each side, the outer one of twins
local function rearWheels(veh)
  local ahead, up = veh:getDirectionVector(), veh:getDirectionVectorUp()
  local rx, ry, rz = ahead.y * up.z - ahead.z * up.y, ahead.z * up.x - ahead.x * up.z, ahead.x * up.y - ahead.y * up.x
  local best = {}
  for i = 0, veh:getWheelCount() - 1 do
    local nodes = veh:getWheelAxisNodes(i)
    if nodes and nodes[1] and nodes[2] then
      local a, b = veh:getNodePosition(nodes[1]), veh:getNodePosition(nodes[2])
      local w = { a = nodes[1], b = nodes[2] }
      w.width = max(0.16, min(0.9, 1.1 * sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2)))
      w.front = a.x * ahead.x + a.y * ahead.y + a.z * ahead.z
      w.out = a.x * rx + a.y * ry + a.z * rz
      local side = w.out < 0 and 1 or 2
      w.out = math.abs(w.out)
      local other = best[side]
      if not other or w.front < other.front - 0.3 or (w.front < other.front + 0.3 and w.out > other.out) then best[side] = w end
    end
  end
  return best
end

local function lookAtCar(veh)
  local id = veh:getId()
  local old = car and car.id == id and car.wheels or {}
  car = { id = id, wheels = {} }
  if veh:getJBeamFilename() == 'unicycle' then return end -- the player on foot
  for side, w in pairs(rearWheels(veh)) do
    local o = old[side]
    car.wheels[side] = o and o.a == w.a and o.b == w.b and o or w
  end
end

local function onRoad(x, y)
  if not roads then
    roads = {}
    for _, road in ipairs(util.objectsOf('DecalRoad')) do
      if (tonumber(util.field(road, 'drivability')) or 0) > 0 then
        local box = road:getWorldBox()
        roads[#roads + 1] = { id = road:getId(), x1 = box.minExtents.x, y1 = box.minExtents.y, x2 = box.maxExtents.x, y2 = box.maxExtents.y }
      end
    end
  end
  for _, r in ipairs(roads) do
    if x > r.x1 and y > r.y1 and x < r.x2 and y < r.y2 then
      if not r.line then
        r.line = {}
        local road = scenetree.findObjectById(r.id)
        if road then util.walkRoad(road, 2, function(px, py, half) r.line[#r.line + 1] = { px, py, (half + 0.2) ^ 2 + 1 } end) end
      end
      for _, p in ipairs(r.line) do -- a point every 2 m, so the nearest is at most 1 m along the road
        if (x - p[1]) ^ 2 + (y - p[2]) ^ 2 < p[3] then return true end
      end
    end
  end
  return false
end

local function roll(w, veh, terrain, at, hub)
  local a, b = veh:getNodePosition(w.a), veh:getNodePosition(w.b)
  local x, y, z = hub.x + (a.x + b.x) / 2, hub.y + (a.y + b.y) / 2, hub.z + (a.z + b.z) / 2
  at:set(x, y, 0)
  local ground = terrain:getHeight(at)
  local high = ground and z - ground
  if not high or high < 0 then w.x, w.road = nil, nil return end
  -- the lowest the wheel ever was above the ground is about its radius
  w.low = min(w.low or 1.2, max(0.15, high))
  if high > w.low * 1.25 + 0.1 then w.x, w.road = nil, nil return end
  local far = w.x and sqrt((x - w.x) ^ 2 + (y - w.y) ^ 2)
  if far and far < STEP then return end
  if not green[terrain:getMaterialIdxWs(at)] or onRoad(x, y) then w.x, w.road = nil, nil return end
  if far and far < JUMP then
    local road = w.road and w.points < POINTS and scenetree.findObjectById(w.road)
    if not road then
      w.road, w.points = newPiece(w.width), 1
      road = scenetree.findObjectById(w.road)
      road:insertNodeNoRegen(vec3(w.x, w.y, w.ground), w.width, -1)
    end
    road:insertNodeNoRegen(vec3(x, y, ground), w.width, -1)
    road:regenerate()
    w.points = w.points + 1
  else
    w.road = nil
  end
  w.x, w.y, w.ground = x, y, ground
end

-- greenGround: terrain material index -> true
function M.start(greenGround)
  if not scenetree.findObject(MATERIAL) then loadJsonMaterialsFile(MATERIAL_FILE) end
  green, roads, car, wait = greenGround, nil, nil, 0
end

function M.stop()
  for _, id in pairs(pieces) do
    local road = scenetree.findObjectById(id)
    if road then road:delete() end
  end
  pieces, first, M.pieces = {}, 1, 0
  green, roads, car = nil, nil, nil
end

function M.update(dt)
  if not green then return end
  local veh, terrain = be:getPlayerVehicle(0), core_terrain.getTerrain()
  if not veh or not terrain then car = nil return end
  wait = wait - dt
  if wait <= 0 or not car or car.id ~= veh:getId() then
    wait = LOOK
    lookAtCar(veh)
  end
  local at, hub = vec3(0, 0, 0), veh:getPosition()
  for _, w in pairs(car.wheels) do roll(w, veh, terrain, at, hub) end
end

return M
