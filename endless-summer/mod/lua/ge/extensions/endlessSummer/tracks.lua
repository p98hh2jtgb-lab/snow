-- Endless Summer, tyre tracks: the player's car presses a track into the green ground.
--
-- The game leaves marks on asphalt only. Here a track is made of two things, because each is good at one half of the job:
-- 1. Prints: decals like those the world editor places by hand, each as long as the tyre is wide. The engine shows one
--    in the next frame, so a track ends under its wheel at any speed. But it sorts and copies all of them again for
--    every frame, so they cost frame time that grows with the way driven (0.7 had prints only).
-- 2. DecalRoads: ready in video memory, hundreds cost nearly nothing. But the engine shows a road half a second after its
--    last change (0.6 had roads only, which grew with the car and stayed invisible until it stopped).
-- So the wheels leave prints, and a stretch that lies well behind the car becomes a road that is never changed again.

local util = require('ge/extensions/endlessSummer/util')
local sqrt, min, max, abs = math.sqrt, math.min, math.max, math.abs

local clock = os.clockhp or os.clock

-- layTime, roadTime: seconds spent on prints and on roads since the panel asked last
local M = { prints = 0, roads = 0, layTime = 0, roadTime = 0 }

local MATERIAL_FILE = '/art/endlessSummer/tracks/main.materials.json'
local PRINT, ROAD = 'endlessSummer_track_print', 'endlessSummer_track_road' -- materials
local TEMPLATE = PRINT .. '_decal'
local STRETCH = 32         -- prints that become one road, about 10 m. A multiple of 4, because its texture is 4 prints long
local BEHIND = 20          -- metres from the car where a stretch becomes a road, so that nobody sees it happen
local MAX_PRINTS = 600     -- with more than this the oldest stretch becomes a road wherever the car is
local MAX_ROADS = 1000
local BOTH = 0.7           -- seconds the prints stay after their road was made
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
local roads = nil          -- roads a car can drive on: { box, id, parts = see partsOf() }
local ready = 0            -- how many of them have their parts
-- A stretch is { ids = of its prints, points = the way it goes, width, ux, uy = where it was heading last }
local finished = {}        -- stretches that will become roads, the oldest first
local fading = {}          -- stretches that have a road, until their prints go: { ids, left = seconds }
local made, first = {}, 1  -- ids of our roads, the oldest at `first`
-- wheels: { a, b = axis nodes, width, side, last = where it was a frame ago, ok = on green ground, looked at checkX,
--   checkY, x, y = where its last print ends, stretch = what it is printing on }
-- sides: { prints of the left / right wheels, at = the newest }
local car = nil            -- { id, wheels, sides }
local sizes = nil          -- axis node -> radius of the wheel, told by the car
local wait = 0

-- Prints and roads --------------------------------------------------------------------------------

-- Only when the tracks are switched on, never while driving: the engine builds the material anew each time it is set.
-- 0.7 and 0.8 set it for every print, which took milliseconds in every frame.
local function makeTemplate()
  local data = scenetree.findObject(TEMPLATE)
  if data then return data:setField('material', 0, PRINT) end
  data = createObject('DecalData')
  -- pixel sizes: how small it looks when it fades out, more than 150 m away by Torque's formula
  for field, value in pairs({ material = PRINT, size = '1', renderPriority = '8', clippingAngle = '60',
      fadeStartPixelSize = '5', fadeEndPixelSize = '2.5' }) do
    data:setField(field, 0, value)
  end
  data.canSave = false
  data:registerObject(TEMPLATE)
end

-- x, y: the middle. ux, uy: the way the wheel rolls. dx, dy: slope of the ground. Returns the id.
local function lay(template, size, x, y, z, ux, uy, dx, dy)
  local n = sqrt(1 + dx * dx + dy * dy)
  local nx, ny, nz = -dx / n, -dy / n, 1 / n
  local up = dx * ux + dy * uy
  local f = sqrt(1 + up * up)
  local fx, fy, fz = ux / f, uy / f, up / f
  local left = vec3(fz * ny - fy * nz, fx * nz - fz * nx, fy * nx - fx * ny) -- turns the tread the way the roads have it
  local decal = Engine.Render.DecalMgr.addDecalTangent(vec3(x, y, z), vec3(nx, ny, nz), left, template, size, -1, STAYS, 1)
  if not decal then return nil end
  M.prints = M.prints + 1
  return decal.id
end

-- Only ids are kept: the engine deletes decals by itself, for example when the map ends.
local function erase(ids)
  local decals = Engine.Render.DecalMgr
  for _, id in ipairs(ids) do
    local decal = decals.getDecalInstance(id)
    local ok, name = pcall(function() return decal.template:getName() end)
    if ok and name == TEMPLATE then decals.removeDecal(decal) end
  end
  M.prints = M.prints - #ids
end

local function deleteRoad(place)
  local road = scenetree.findObjectById(made[place])
  if road then road:delete() end
  made[place] = nil
  M.roads = M.roads - 1
end

local function makeRoad(stretch)
  local road = createObject('DecalRoad')
  for name, value in pairs({ material = ROAD, textureLength = string.format('%.3f', stretch.width * 4), renderPriority = '8',
      drivability = '-1', improvedSpline = 'true', overObjects = 'false', distanceFade = '250 50', decalBias = '0.01' }) do
    road:setField(name, 0, value)
  end
  road.canSave = false
  road:registerObject('')
  scenetree.MissionGroup:addObject(road)
  for _, p in ipairs(stretch.points) do road:insertNodeNoRegen(vec3(p[1], p[2], p[3]), stretch.width, -1) end
  road:regenerate()
  made[first + M.roads] = road:getId()
  M.roads = M.roads + 1
  if M.roads > MAX_ROADS then
    deleteRoad(first)
    first = first + 1
  end
end

-- The wheel leaves the ground, the grass or its line
local function finish(w)
  local s = w.stretch
  if not s then return end
  w.stretch = nil
  if #s.ids % 2 == 1 then s.points[#s.points + 1] = s.stop end
  finished[#finished + 1] = s
end

local function tidy(dt, x, y)
  for _ = 1, 3 do -- not more in one frame, or it gets long
    local old = finished[1]
    if not old then break end
    local p = old.points[#old.points]
    if M.prints <= MAX_PRINTS and (p[1] - x) ^ 2 + (p[2] - y) ^ 2 < BEHIND * BEHIND then break end
    local from = clock()
    table.remove(finished, 1)
    fading[#fading + 1] = { ids = old.ids, left = BOTH }
    makeRoad(old)
    M.roadTime = M.roadTime + clock() - from
  end
  for _, f in ipairs(fading) do f.left = f.left - dt end
  local from = clock()
  while fading[1] and fading[1].left <= 0 do erase(table.remove(fading, 1).ids) end
  M.layTime = M.layTime + clock() - from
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
      local w = { a = nodes[1], b = nodes[2], out = abs(out), front = a.x * ahead.x + a.y * ahead.y + a.z * ahead.z,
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
    for _, w in pairs(car and car.wheels or {}) do finish(w) end
    car, sizes = { id = id, wheels = {}, sides = { left = { at = 0 }, right = { at = 0 } } }, nil
  end
  local old = car.wheels
  car.wheels = {}
  for a, w in pairs(veh:getJBeamFilename() == 'unicycle' and {} or pickWheels(veh)) do -- unicycle: the player on foot
    local o = old[a]
    if o and o.b == w.b then
      if abs(w.width / o.width - 1) > 0.1 then o.width = w.width end -- other tyres. The nodes always shake a little
      w = o
      old[a] = nil
    end
    car.wheels[a] = w
  end
  for _, w in pairs(old) do finish(w) end
  veh:queueLuaCommand(ASK_SIZES) -- every time, because other tyres can be fitted
end

-- The answer of the car
function M.wheelSizes(id, list)
  if car and car.id == id then sizes = list end
end

local function listRoads()
  roads, ready = {}, 0
  for _, road in ipairs(util.objectsOf('DecalRoad')) do
    if (tonumber(util.field(road, 'drivability')) or 0) > 0 then
      local box = road:getWorldBox()
      roads[#roads + 1] = { id = road:getId(), x1 = box.minExtents.x, y1 = box.minExtents.y, x2 = box.maxExtents.x, y2 = box.maxExtents.y }
    end
  end
end

-- Parts of 32 points with a box each. A long road has thousands of points, too many to look at for every wheel.
local function partsOf(r)
  if r.parts then return r.parts end
  r.parts = {}
  local road, part = scenetree.findObjectById(r.id), nil
  if road then
    util.walkRoad(road, 2, function(x, y, half)
      local far = (half + 0.2) ^ 2 + 1 -- a point every 2 m, so the nearest is at most 1 m along the road
      local reach = sqrt(far)
      if not part or #part == 32 then
        part = { x1 = x, y1 = y, x2 = x, y2 = y }
        r.parts[#r.parts + 1] = part
      end
      part.x1, part.y1 = min(part.x1, x - reach), min(part.y1, y - reach)
      part.x2, part.y2 = max(part.x2, x + reach), max(part.y2, y + reach)
      part[#part + 1] = { x, y, far }
    end)
  end
  return r.parts
end

local function inside(box, x, y) return x > box.x1 and y > box.y1 and x < box.x2 and y < box.y2 end

local function onRoad(x, y)
  for _, r in ipairs(roads) do
    if inside(r, x, y) then
      for _, part in ipairs(partsOf(r)) do
        if inside(part, x, y) then
          for _, p in ipairs(part) do
            if (x - p[1]) ^ 2 + (y - p[2]) ^ 2 < p[3] then return true end
          end
        end
      end
    end
  end
  return false
end

local function lift(w)
  w.x = nil
  finish(w)
end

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

local function roll(w, veh, terrain, template, at, hub)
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
    local s = w.stretch
    if pressed(side, cx, cy, ux, uy) then
      finish(w)
    else
      if s and (#s.ids == STRETCH or s.width ~= w.width or ux * s.ux + uy * s.uy < 0.7) then
        finish(w)
        s = nil
      end
      local from = clock()
      local id = lay(template, w.width, cx, cy, height(cx, cy) or ground, ux, uy, dx, dy)
      M.layTime = M.layTime + clock() - from
      if id then
        if not s then
          s = { ids = {}, points = { { fromX, fromY, height(fromX, fromY) or ground } }, width = w.width }
          w.stretch = s
        end
        s.ids[#s.ids + 1], s.ux, s.uy = id, ux, uy
        s.stop = { w.x, w.y, height(w.x, w.y) or ground }
        if #s.ids % 2 == 0 then s.points[#s.points + 1] = s.stop end
        side.at = side.at % RECENT + 1
        side[side.at] = { x = cx, y = cy, ux = ux, uy = uy, size = w.width }
      end
    end
  end
end

-- greenGround: terrain material index -> true
function M.start(greenGround)
  if not scenetree.findObject(PRINT) or not scenetree.findObject(ROAD) then loadJsonMaterialsFile(MATERIAL_FILE) end
  makeTemplate()
  green, roads, car, wait = greenGround, nil, nil, 0
end

function M.stop()
  for _, w in pairs(car and car.wheels or {}) do finish(w) end
  for _, list in ipairs({ finished, fading }) do
    for _, s in ipairs(list) do erase(s.ids) end
  end
  while M.roads > 0 do
    deleteRoad(first)
    first = first + 1
  end
  finished, fading, made, first, M.prints = {}, {}, {}, 1, 0
  green, roads, car = nil, nil, nil
end

-- Called right before a frame is drawn, when the car already stands where the picture will show it.
function M.update(dt)
  if not green then return end
  local veh, terrain, template = be:getPlayerVehicle(0), core_terrain.getTerrain(), scenetree.findObject(TEMPLATE)
  if not veh or not terrain or not template then
    for _, w in pairs(car and car.wheels or {}) do finish(w) end
    car = nil
    return
  end
  if not roads then listRoads() end
  wait = wait - dt
  if wait <= 0 or not car or car.id ~= veh:getId() then
    wait = LOOK
    lookAtCar(veh)
  end
  local at, hub = vec3(0, 0, 0), veh:getPosition()
  for _, w in pairs(car.wheels) do roll(w, veh, terrain, template, at, hub) end
  tidy(dt, hub.x, hub.y)
  if ready < #roads then -- one per frame, before the car gets there
    ready = ready + 1
    partsOf(roads[ready])
  end
end

return M
