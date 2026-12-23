-- Endless Summer, tyre tracks: the player's car presses a track into the green ground.
--
-- The game leaves marks on asphalt only. Here the wheels print decals, the kind the world editor places by hand. The
-- engine cuts one to the ground in the frame that first shows it, so a track ends under its wheel at any speed.
-- (0.5 and 0.6 drew DecalRoads. The engine shows a road half a second after its last change, so one that grows all the
-- time stays invisible until the car stops.)
-- A print is as long as the tyre is wide. Four in a row become one long decal, so that there are fewer.

local util = require('ge/extensions/endlessSummer/util')
local sqrt, min, max, abs = math.sqrt, math.min, math.max, math.abs

local M = { count = 0 }

local MATERIAL_FILE = '/art/endlessSummer/tracks/main.materials.json'
local PRINT, LONG = 'endlessSummer_track_print', 'endlessSummer_track_long' -- materials
local ROW = 4              -- prints in a long decal, whose texture is this much longer than the track in it is wide
local MAX = 6000           -- decals, 3 km of driving and more
local RECENT = 60          -- prints of each side of the car that are kept in mind, about 18 m
local JUMP = 10            -- metres, a wheel that moved further in one frame was teleported
local LOOK = 1             -- seconds between two looks at which car it is and where its wheels sit
local STAYS = 1            -- decal flag: no life span. 2 would save it with the map

-- Runs in the car's own Lua
local ASK_SIZES = [[
  local t = {}
  for _, w in pairs(wheels.wheels) do t[#t + 1] = string.format('[%d]=%.3f,[%d]=%.3f', w.node1, w.radius, w.node2, w.radius) end
  obj:queueGameEngineLua('if extensions.endlessSummer then extensions.endlessSummer.wheelSizes(' .. obj:getId() .. ', {' .. table.concat(t, ',') .. '}) end')
]]

local green = nil          -- terrain material index -> true, nil while switched off
local roads = nil          -- roads a car can drive on: { box, id, line = points of the middle, once needed }
local laid, first, last = {}, 1, 0 -- ids of our decals, the oldest at `first`
-- wheels: { a, b = axis nodes, width, side, last = where it was a frame ago, ok = on green ground, looked at checkX,
--   checkY, x, y = where its last print ends, row = the prints that will become a long one }
-- sides: { prints of the left / right wheels, at = the newest }
local car = nil            -- { id, wheels, sides }
local sizes = nil          -- axis node -> radius of the wheel, told by the car
local wait = 0

-- Decals ------------------------------------------------------------------------------------------

local function template(material)
  local name = material .. '_decal'
  local data = scenetree.findObject(name)
  if data then
    data:setField('material', 0, material)
    return data
  end
  data = createObject('DecalData')
  -- pixel sizes: how small it looks when it fades out, more than 150 m away by Torque's formula
  for field, value in pairs({ material = material, size = '1', renderPriority = '8', clippingAngle = '60',
      fadeStartPixelSize = material == LONG and '20' or '5', fadeEndPixelSize = material == LONG and '10' or '2.5' }) do
    data:setField(field, 0, value)
  end
  data.canSave = false
  data:registerObject(name)
  return data
end

-- Only the id is kept: the engine deletes decals by itself, for example when the map ends.
local function erase(place)
  local id = laid[place]
  if not id then return end
  laid[place] = nil
  M.count = M.count - 1
  local decals = Engine.Render.DecalMgr
  local decal = decals.getDecalInstance(id)
  local ok, name = pcall(function() return decal.template:getName() end)
  if ok and (name == PRINT .. '_decal' or name == LONG .. '_decal') then decals.removeDecal(decal) end
end

-- x, y: the middle. ux, uy: the way the wheel rolls. dx, dy: slope of the ground. Returns its place in `laid`.
local function lay(material, size, x, y, ux, uy, dx, dy, height)
  local z = height(x, y)
  if not z then return nil end
  local n = sqrt(1 + dx * dx + dy * dy)
  local nx, ny, nz = -dx / n, -dy / n, 1 / n
  local up = dx * ux + dy * uy
  local f = sqrt(1 + up * up)
  local fx, fy, fz = ux / f, uy / f, up / f
  local right = vec3(fy * nz - fz * ny, fz * nx - fx * nz, fx * ny - fy * nx)
  local decal = Engine.Render.DecalMgr.addDecalTangent(vec3(x, y, z), vec3(nx, ny, nz), right, template(material), size, -1, STAYS, 1)
  if not decal then return nil end
  last = last + 1
  laid[last] = decal.id
  M.count = M.count + 1
  while M.count > MAX do
    erase(first)
    first = first + 1
  end
  return last
end

-- Wheels ------------------------------------------------------------------------------------------

-- The front and the rear wheel of each side, the outer ones of twins
local function pickWheels(veh)
  local ahead, up = veh:getDirectionVector(), veh:getDirectionVectorUp()
  local rx, ry, rz = ahead.y * up.z - ahead.z * up.y, ahead.z * up.x - ahead.x * up.z, ahead.x * up.y - ahead.y * up.x
  local best = {}
  for i = 0, veh:getWheelCount() - 1 do
    local nodes = veh:getWheelAxisNodes(i)
    if nodes and nodes[1] and nodes[2] then
      local a, b = veh:getNodePosition(nodes[1]), veh:getNodePosition(nodes[2])
      local out = a.x * rx + a.y * ry + a.z * rz
      local w = { a = nodes[1], b = nodes[2], out = abs(out), front = a.x * ahead.x + a.y * ahead.y + a.z * ahead.z, row = {},
        side = out < 0 and 'left' or 'right', width = max(0.16, min(0.5, 1.1 * sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2))) }
      for _, way in ipairs({ 1, -1 }) do
        local other = best[w.side .. way]
        local further = other and (w.front - other.front) * way
        if not other or further > 0.3 or (further > -0.3 and w.out > other.out) then best[w.side .. way] = w end
      end
    end
  end
  local wheels = {}
  for _, w in pairs(best) do wheels[w.a] = w end -- a trailer may have one axle only
  return wheels
end

local function lookAtCar(veh)
  local id = veh:getId()
  if not car or car.id ~= id then
    car, sizes = { id = id, wheels = {}, sides = { left = { at = 0 }, right = { at = 0 } } }, nil
  end
  local old = car.wheels
  car.wheels = {}
  if veh:getJBeamFilename() == 'unicycle' then return end -- the player on foot
  for a, w in pairs(pickWheels(veh)) do
    local o = old[a]
    if o and o.b == w.b then
      o.width = w.width
      w = o
    end
    car.wheels[a] = w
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

local function lift(w) w.x, w.row = nil, {} end

-- True when a wheel of this side has just pressed a track here: the rear tyre rolls in the track of the front one,
-- and a car that goes back in its own.
local function pressed(side, x, y, ux, uy)
  for i = 1, #side do
    local p = side[i]
    local ax, ay = x - p.x, y - p.y
    if abs(ax * p.ux + ay * p.uy) < p.size * 0.55 and abs(ax * p.uy - ay * p.ux) < p.size * 0.35 and abs(ux * p.ux + uy * p.uy) > 0.9 then
      return true
    end
  end
  return false
end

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

  local before = w.last or { x, y }
  w.last = { x, y }
  if (x - before[1]) ^ 2 + (y - before[2]) ^ 2 > JUMP * JUMP then return lift(w) end
  if not w.checkX or (x - w.checkX) ^ 2 + (y - w.checkY) ^ 2 > 0.16 then
    at:set(x, y, 0)
    w.checkX, w.checkY, w.ok = x, y, green[terrain:getMaterialIdxWs(at)] and not onRoad(x, y)
  end
  if not w.ok then return lift(w) end
  if not w.x then
    w.x, w.y = x, y
    return
  end

  -- As many prints as it takes, so that the middle of the wheel is never more than half a print from the end. The
  -- millimetre is needed: without it a wheel exactly in between gets prints forth and back for ever.
  local side = car.sides[w.side]
  for _ = 1, JUMP / 0.1 do
    local far = sqrt((x - w.x) ^ 2 + (y - w.y) ^ 2)
    if not (far > w.width * 0.5 + 0.001) then return end
    local ux, uy = (x - w.x) / far, (y - w.y) / far
    local length = w.width / sqrt(1 + (dx * ux + dy * uy) ^ 2) -- seen from above
    local fromX, fromY = w.x, w.y
    w.x, w.y = fromX + ux * length, fromY + uy * length
    local cx, cy = (fromX + w.x) / 2, (fromY + w.y) / 2
    local place = not pressed(side, cx, cy, ux, uy) and lay(PRINT, w.width, cx, cy, ux, uy, dx, dy, height)
    if place then
      side.at = side.at % RECENT + 1
      side[side.at] = { x = cx, y = cy, ux = ux, uy = uy, size = w.width }
      local row = w.row
      if row[1] and ux * row[#row].ux + uy * row[#row].uy < 0.9 then row = {} end -- not in one line
      row[#row + 1] = { place = place, x = fromX, y = fromY, ux = ux, uy = uy }
      w.row = row
      if #row == ROW then
        local lx, ly = w.x - row[1].x, w.y - row[1].y
        local l = sqrt(lx * lx + ly * ly)
        if lay(LONG, w.width * ROW, (w.x + row[1].x) / 2, (w.y + row[1].y) / 2, lx / l, ly / l, dx, dy, height) then
          for _, p in ipairs(row) do erase(p.place) end
        end
        w.row = {}
      end
    else
      w.row = {}
    end
  end
end

-- greenGround: terrain material index -> true
function M.start(greenGround)
  if not scenetree.findObject(PRINT) or not scenetree.findObject(LONG) then loadJsonMaterialsFile(MATERIAL_FILE) end
  green, roads, car, wait = greenGround, nil, nil, 0
end

function M.stop()
  for place = first, last do erase(place) end
  laid, first, last, M.count = {}, 1, 0, 0
  green, roads, car = nil, nil, nil
end

-- Called right before a frame is drawn, when the car already stands where the picture will show it.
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
