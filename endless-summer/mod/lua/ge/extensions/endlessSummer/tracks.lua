-- Endless Summer, tyre tracks: the player's car presses a track into the green ground.
--
-- The game leaves marks on asphalt only. Here the front and rear wheels draw DecalRoads, which lie on the terrain like
-- the map's own ones. The last point of a track moves along under its wheel in every frame, so it never falls behind.
-- A track is cut into short pieces, because the engine fits a whole piece to the ground again each time it changes.
-- The oldest pieces go when there are too many.

local util = require('ge/extensions/endlessSummer/util')
local sqrt, min, max = math.sqrt, math.min, math.max

local M = { pieces = 0 }

local MATERIAL = 'endlessSummer_tracks'
local MATERIAL_FILE = '/art/endlessSummer/tracks/main.materials.json'
local STEP = 1.2           -- metres between two points of a track
local FIRST = 0.2          -- metres the wheel has to be ahead of the last point before the next one is made
local JUMP = 10            -- metres, a wheel that moved further in one frame was teleported
local POINTS = 20          -- points per piece
local MAX_PIECES = 1000    -- about 6 km of driving
local LOOK = 1             -- seconds between two looks at which car it is and where its wheels sit

-- Runs in the car's own Lua
local ASK_SIZES = [[
  local t = {}
  for _, w in pairs(wheels.wheels) do t[#t + 1] = string.format('[%d]=%.3f,[%d]=%.3f', w.node1, w.radius, w.node2, w.radius) end
  obj:queueGameEngineLua('if extensions.endlessSummer then extensions.endlessSummer.wheelSizes(' .. obj:getId() .. ', {' .. table.concat(t, ',') .. '}) end')
]]

local green = nil          -- terrain material index -> true, nil while switched off
local roads = nil          -- roads a car can drive on: { box, id, line = points of the middle, once needed }
local pieces, first = {}, 1 -- ids of our DecalRoads, the oldest at `first`
-- wheels: { a, b = axis nodes, width, last = where it was a frame ago, ok = on green ground, looked at checkX, checkY,
--   x, y, z = the last fixed point, road = id of the piece, points, moving = its last point follows the wheel, reach }
local car = nil            -- { id, wheels }
local sizes = nil          -- axis node -> radius of the wheel, told by the car
local wait = 0

local function newPiece(priority)
  local road = createObject('DecalRoad')
  for name, value in pairs({ material = MATERIAL, textureLength = '1.2', renderPriority = priority, drivability = '-1',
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
  return road
end

-- The front and the rear wheel of each side, the outer ones of twins
local function pickWheels(veh)
  local ahead, up = veh:getDirectionVector(), veh:getDirectionVectorUp()
  local rx, ry, rz = ahead.y * up.z - ahead.z * up.y, ahead.z * up.x - ahead.x * up.z, ahead.x * up.y - ahead.y * up.x
  local best = {}
  for i = 0, veh:getWheelCount() - 1 do
    local nodes = veh:getWheelAxisNodes(i)
    if nodes and nodes[1] and nodes[2] then
      local a, b = veh:getNodePosition(nodes[1]), veh:getNodePosition(nodes[2])
      local front, out = a.x * ahead.x + a.y * ahead.y + a.z * ahead.z, a.x * rx + a.y * ry + a.z * rz
      local w = { a = nodes[1], b = nodes[2], out = math.abs(out), front = front, reach = 0,
        width = max(0.16, min(0.9, 1.1 * sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2))) }
      for _, way in ipairs({ 1, -1 }) do
        local place = (out < 0 and 'left' or 'right') .. way
        local other = best[place]
        local further = other and (front - other.w.front) * way
        if not other or further > 0.3 or (further > -0.3 and w.out > other.w.out) then best[place] = { w = w, way = way } end
      end
    end
  end
  local out, seen = {}, {}
  for _, place in ipairs({ 'left-1', 'right-1', 'left1', 'right1' }) do
    local b = best[place]
    if b and not seen[b.w] then -- a trailer may have one axle only
      seen[b.w] = true
      b.w.priority = b.way == 1 and '9' or '8' -- the rear tyre rolls over the track of the front one
      out[place] = b.w
    end
  end
  return out
end

local function lookAtCar(veh)
  local id = veh:getId()
  local old = car and car.id == id and car.wheels or {}
  if not car or car.id ~= id then sizes = nil end
  car = { id = id, wheels = {} }
  if veh:getJBeamFilename() == 'unicycle' then return end -- the player on foot
  for place, w in pairs(pickWheels(veh)) do
    local o = old[place]
    if o and o.a == w.a and o.b == w.b then
      o.width = w.width
      w = o
    end
    car.wheels[place] = w
  end
  veh:queueLuaCommand(ASK_SIZES) -- every time, because other tyres can be fitted
end

-- The answer of the car
function M.wheelSizes(id, list)
  if car and car.id == id then sizes = list end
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

local function lift(w) w.x, w.road, w.moving, w.reach = nil, nil, false, 0 end

local function roll(w, veh, terrain, at, hub)
  local a, b = veh:getNodePosition(w.a), veh:getNodePosition(w.b)
  local x, y, z = hub.x + (a.x + b.x) / 2, hub.y + (a.y + b.y) / 2, hub.z + (a.z + b.z) / 2
  local function height(px, py)
    at:set(px, py, 0)
    return terrain:getHeight(at)
  end
  local ground, gx, gy = height(x, y), height(x + 0.3, y), height(x, y + 0.3)
  if not (ground and gx and gy) then return lift(w) end
  -- the point of the slope nearest to the hub is where the tyre stands
  local dx, dy = (gx - ground) / 0.3, (gy - ground) / 0.3
  local steep = 1 + dx * dx + dy * dy
  local high = (z - ground) / sqrt(steep)
  if high < 0 or high > (sizes and sizes[w.a] or 0.9) * 1.1 + 0.08 then return lift(w) end
  x, y = x + dx * (z - ground) / steep, y + dy * (z - ground) / steep

  -- a frame ahead, because the picture shows the car later than its position is known here
  local last = w.last or { x, y }
  local mx, my = x - last[1], y - last[2]
  w.last = { x, y }
  if mx * mx + my * my > JUMP * JUMP then return lift(w) end
  if not w.checkX or (x - w.checkX) ^ 2 + (y - w.checkY) ^ 2 > 0.16 then
    at:set(x, y, 0)
    w.checkX, w.checkY, w.ok = x, y, green[terrain:getMaterialIdxWs(at)] and not onRoad(x, y)
  end
  if not w.ok then return lift(w) end
  x, y = x + mx, y + my
  local point = vec3(x, y, ground + dx * mx + dy * my)
  if not w.x then
    w.x, w.y, w.z = point.x, point.y, point.z
    return
  end

  local far = sqrt((x - w.x) ^ 2 + (y - w.y) ^ 2)
  if far < w.reach - 0.3 then -- the car turned round, a new track starts here
    lift(w)
    w.x, w.y, w.z = point.x, point.y, point.z
    return
  end
  if far < FIRST or far < w.reach + 0.01 then return end
  local road = w.road and scenetree.findObjectById(w.road)
  if not road then
    road = newPiece(w.priority)
    road:insertNodeNoRegen(vec3(w.x, w.y, w.z), w.width, -1)
    w.road, w.points, w.moving = road:getId(), 1, false
  end
  if w.moving then
    road:setNodePosition(w.points - 1, point)
  else
    road:insertNodeNoRegen(point, w.width, -1)
    w.points, w.moving = w.points + 1, true
  end
  road:regenerate()
  w.reach = far
  if far >= STEP then -- this point stays, the next one starts from here
    w.x, w.y, w.z, w.moving, w.reach = point.x, point.y, point.z, false, 0
    if w.points >= POINTS then w.road = nil end
  end
end

-- greenGround: terrain material index -> true
function M.start(greenGround)
  if not scenetree.findObject(MATERIAL) then loadJsonMaterialsFile(MATERIAL_FILE) end
  green, roads, car, wait = greenGround, nil, nil, 0
  sizes = nil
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
