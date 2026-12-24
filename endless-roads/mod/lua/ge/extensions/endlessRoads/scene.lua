-- Endless Roads: another scene round the very same drive.
--
-- The player presses Record and drives. The game records its own replay of it, and here the way of the car is written down: where it went,
-- where it was in the air, how fast it took off, and where it hit something. Then one of five lands is built along that way (land.lua):
-- mountains, volcanoes or dunes on both sides. Where the car drove the ground stays the map's own, so the drive stays what it was, also
-- when the player drives it again himself. The replay shows the same jump in the new land. The map's ground gets the picture of the land
-- (endlessRoads.lua), and its painted roads are out of sight.
--
-- What the car touched stays, what else the map has there goes and comes back (clearing.lua, forest.lua). Nothing is lost.

local util = require('ge/extensions/endlessRoads/util')
local mesh = require('ge/extensions/endlessRoads/mesh')
local forest = require('ge/extensions/endlessRoads/forest')
local clearing = require('ge/extensions/endlessRoads/clearing')
local placed = require('ge/extensions/endlessRoads/placed')
local land = require('ge/extensions/endlessRoads/land')
local alives = require('ge/extensions/endlessRoads/alive')
local floor, max, min, sqrt = math.floor, math.max, math.min, math.sqrt

local M = {
  busy = false,      -- building
  waiting = false,   -- for the trees to go, forest.lua has to work first
  recording = false,
  info = nil,        -- { squares, tops } of the land that stands
  problem = nil,
  changed = false,   -- something new for the panel
}

M.NONE = 'Get into a car first, then record.'
M.SHORT = 'That was too short. Record at least 30 m of driving.'
M.PLAYING = 'Stop the replay first.'
M.NO_REPLAY = 'The replay of this drive is not there any more. Record it again.'

local FILE = 'settings/endlessRoads_scenes.json'
local PREFIX = 'endlessRoads_scene_'
local FILES = { endlessRoads_land_canyon = '/art/endlessRoads/land/main.materials.json', endlessRoads_jump_lava = '/art/endlessRoads/jump/main.materials.json' }

local MOST = 3000          -- metres of a drive, then the recording stops by itself
local LEAST = 30
local EACH = 1.5           -- metres between two places that are written down
local JUMPED = 30          -- metres in one frame: the car was put somewhere else
local UP = 0.6             -- metres higher than it stands: the car is in the air
local FLIGHT, LEAP = 0.35, 5 -- seconds and metres of a jump that counts
local CRASH = 9            -- metres per second lost in a tenth of a second: it has hit something

local SLICE = 0.004        -- seconds of work per frame
local STEP = 2             -- metres between two places of the way when it is built
local CLEAR = land.FAR + 4 -- metres to each side where the trees, things and painted roads of the map go
local CELL = 12            -- metres of a square on the map of that

local shapes = mesh.new(PREFIX, {})
local alive = alives.new(shapes, PREFIX)

local clock = os.clockhp or os.clock
local job, sliceEnd = nil, 0
local stands = false

local function pace()
  if job and coroutine.running() == job and clock() > sliceEnd then coroutine.yield() end
end
shapes.pace = pace

local from, DOWN = vec3(0, 0, 0), vec3(0, 0, -1)
local terrain

-- Height of the ground or of what stands on it, looked at from `z` downwards. -1000 where there is nothing
local function ground(x, y, z)
  from:set(x, y, z)
  local d = castRayStatic(from, DOWN, 500)
  local h = d < 500 - 1e-3 and z - d or -1000
  if terrain then
    from:set(x, y, 0)
    h = max(h, terrain:getHeight(from) or -1000)
  end
  return h
end

-- the drive -----------------------------------------------------------------------------------

local maps -- level -> its drive: { points = { x, y, z, kind, ... }, hits = { x, y, z, tx, ty, ... }, jumps = { { speed, metres } }, metres, seconds, replay, made }
           -- kind: 0 on the ground, 1 in the air, 2 put there by something else than driving
local function drives()
  if not maps then
    local file = jsonReadFile(FILE)
    maps = type(file) == 'table' and type(file.maps) == 'table' and file.maps or {}
  end
  return maps
end

-- The drive on this map, or nil
local function drive()
  local d = drives()[getMissionFilename()]
  return type(d) == 'table' and type(d.points) == 'table' and #d.points >= 8 and type(d.hits) == 'table' and type(d.jumps) == 'table' and d or nil
end

function M.has() return drive() ~= nil end
function M.stamp() return tostring(drive() and drive().made) end

-- For the panel
function M.state()
  local d = drive()
  return { recording = M.recording, metres = M.recording and floor(M.length()) or d and d.metres, seconds = d and d.seconds, jumps = d and d.jumps, replay = d and d.replay and true or false,
    stands = M.info ~= nil, busy = M.busy, problem = M.problem }
end

local rec = nil -- what is recorded now
function M.length() return rec and rec.metres or 0 end

local function replay() return core_replay and core_replay.state and core_replay.state.state end

function M.record()
  local car = be:getPlayerVehicle(0)
  M.problem, M.changed = nil, true
  if not car then M.problem = M.NONE return end
  if replay() == 'playback' then M.problem = M.PLAYING return end
  terrain = core_terrain.getTerrain()
  local p = car:getPosition()
  local ok, long = pcall(function() return car:getInitialLength() end)
  rec = { car = car:getId(), level = getMissionFilename(), points = {}, hits = {}, jumps = {}, metres = 0, seconds = 0, rest = nil, half = max(1.5, min(6, (ok and tonumber(long) or 4.8) / 2)), told = 0 }
  local z = ground(p.x, p.y, p.z + 0.5)
  rec.rest = max(0, min(1.5, p.z - z))
  local fine, result = pcall(function() return core_replay.startRecording() end)
  if fine and type(result) == 'table' then
    rec.mine, rec.replay = result.success == true, result.filename
  else
    log('W', 'endlessRoads', 'scene: the game records no replay: ' .. tostring(result))
  end
  M.recording = true
end

-- One place more. kind as in `maps`
local function put(p, kind)
  local list = rec.points
  for _, v in ipairs({ p.x, p.y, p.z - rec.rest }) do list[#list + 1] = floor(v * 100 + 0.5) / 100 end
  list[#list + 1] = kind
  rec.last, rec.kind = { x = p.x, y = p.y, z = p.z }, kind
end

-- Ends the recording and keeps it
function M.finish()
  if not rec then return end
  local r = rec
  rec, M.recording, M.changed = nil, false, true
  if r.mine then
    local ok, err = pcall(function() core_replay.stopRecording() end)
    if not ok then log('W', 'endlessRoads', 'scene: ' .. tostring(err)) end
  end
  if r.metres < LEAST then
    M.problem = M.SHORT
    return
  end
  drives()[r.level] = { points = r.points, hits = r.hits, jumps = r.jumps, metres = floor(r.metres + 0.5), seconds = floor(r.seconds + 0.5), replay = r.replay, half = r.half,
    made = os.time() .. '_' .. #r.points }
  jsonWriteFile(FILE, { version = 1, maps = maps }, false)
  log('I', 'endlessRoads', string.format('scene: %.0f m in %.0f s recorded, %d jumps, hit something %d times, replay %s', r.metres, r.seconds, #r.jumps, #r.hits / 5, tostring(r.replay)))
  return true
end

-- Every frame. dt: seconds of the game. Returns true when the recording is over
function M.follow(dt)
  if not rec or dt <= 0 then return end
  local car = be:getPlayerVehicle(0)
  if not car or car:getId() ~= rec.car then return M.finish() or true end
  local p = car:getPosition()
  if not rec.last then return put(p, 0) end
  rec.seconds = rec.seconds + dt
  local v = car:getVelocity()
  local far = sqrt((p.x - rec.last.x) ^ 2 + (p.y - rec.last.y) ^ 2 + (p.z - rec.last.z) ^ 2)
  if far > max(JUMPED, v:length() * dt * 3) then
    rec.flight, rec.v = nil, nil
    return put(p, 2)
  end
  local z = ground(p.x, p.y, p.z + 0.5)
  local air = p.z - z > rec.rest + UP
  if air and not rec.flight then
    rec.flight = { x = p.x, y = p.y, t = 0, speed = floor(v:length() * 3.6 + 0.5) }
  elseif rec.flight then
    rec.flight.t = rec.flight.t + dt
    if not air then
      local metres = sqrt((p.x - rec.flight.x) ^ 2 + (p.y - rec.flight.y) ^ 2)
      if rec.flight.t > FLIGHT and metres > LEAP then
        rec.jumps[#rec.jumps + 1] = { rec.flight.speed, floor(metres + 0.5) }
        M.changed = true
      end
      rec.flight = nil
    end
  end
  -- what it runs into. A landing takes speed as well, but upwards
  rec.v, rec.vt = rec.v or v:length(), (rec.vt or 0) + dt
  if rec.vt > 0.1 then
    local now = sqrt(v.x * v.x + v.y * v.y)
    local d = car:getDirectionVector()
    local l = sqrt(d.x * d.x + d.y * d.y)
    if rec.v - now > CRASH and not air and l > 0.1 and #rec.hits < 100 then
      for _, x in ipairs({ p.x + d.x / l * (rec.half + 0.7), p.y + d.y / l * (rec.half + 0.7), p.z - rec.rest, d.x / l, d.y / l }) do rec.hits[#rec.hits + 1] = floor(x * 100 + 0.5) / 100 end
    end
    rec.v, rec.vt = now, 0
  end
  if far >= EACH or air ~= (rec.kind == 1) then
    rec.metres = rec.metres + far
    put(p, air and 1 or 0)
    if rec.metres - rec.told > 100 then rec.told, M.changed = rec.metres, true end
    if rec.metres > MOST then return M.finish() or true end
  end
end

-- the ground along the way --------------------------------------------------------------------

-- Sets of squares of the map
local function squares(size)
  local s = { size = size }
  function s.key(x, y) return floor(x / size) * 65536 + floor(y / size) end
  function s.get(x, y) return s[s.key(x, y)] end
  function s.disc(x, y, r, fn)
    for i = floor((x - r) / size), floor((x + r) / size) do
      for k = floor((y - r) / size), floor((y + r) / size) do
        if ((i + 0.5) * size - x) ^ 2 + ((k + 0.5) * size - y) ^ 2 < r * r then fn(i * 65536 + k) end
      end
    end
  end
  return s
end

-- The way in even steps and a little smoother: { { x, y, z, s, tx, ty, air, cut } }. cut: nothing leads there from the place before
local function wayOf(d)
  local raw, list = d.points, {}
  local section, s = {}, 0
  local function close()
    local n = #section
    if n >= 4 then
      local soft = {}
      for i, a in ipairs(section) do
        local x, y, w = 0, 0, min(3, i - 1, n - i)
        for k = i - w, i + w do x, y = x + section[k].x, y + section[k].y end
        soft[i] = { x = x / (2 * w + 1), y = y / (2 * w + 1), z = a.z, air = a.air }
      end
      for i, a in ipairs(soft) do
        local b, c = soft[max(1, i - 1)], soft[min(n, i + 1)]
        local tx, ty = c.x - b.x, c.y - b.y
        local l = sqrt(tx * tx + ty * ty)
        a.tx, a.ty = l > 0.05 and tx / l or 1, l > 0.05 and ty / l or 0
        a.nx, a.ny = -a.ty, a.tx
        if i > 1 then s = s + sqrt((a.x - soft[i - 1].x) ^ 2 + (a.y - soft[i - 1].y) ^ 2) else a.cut, s = true, s + 100 end
        a.s = s
        list[#list + 1] = a
      end
    end
    section = {}
  end
  local px, py, pz, left
  for i = 1, #raw - 3, 4 do
    local x, y, z, kind = raw[i], raw[i + 1], raw[i + 2], raw[i + 3]
    if kind == 2 or not px then
      close()
      section[1], left = { x = x, y = y, z = z }, STEP
    else
      local l = sqrt((x - px) ^ 2 + (y - py) ^ 2)
      local at = left
      while at <= l do
        local t = at / l
        section[#section + 1] = { x = px + (x - px) * t, y = py + (y - py) * t, z = pz + (z - pz) * t, air = kind == 1 }
        at = at + STEP
      end
      left = at - l
    end
    px, py, pz = x, y, z
  end
  close()
  return list
end

-- the grass of the map ------------------------------------------------------------------------

-- It would grow through rock and lava, so there is none while a land stands: its GroundCover objects may plant nothing. This is what the editor does too
local grown = {}   -- id -> what one could plant
local look = 0     -- seconds until it is looked for new ones, as those of Endless Summer

local function shear()
  local any = false
  for _, cover in ipairs(util.objectsOf('GroundCover')) do
    local id = cover:getId()
    if not grown[id] then
      grown[id] = cover:getField('maxElements', 0)
      cover:setField('maxElements', 0, '0')
      cover:postApply()
      any = true
    end
  end
  if any and flushGroundCoverGrids then flushGroundCoverGrids() end
end

local function regrow()
  if not next(grown) then return end
  for id, many in pairs(grown) do
    local cover = scenetree.findObjectById(id)
    if cover then
      cover:setField('maxElements', 0, many)
      cover:postApply()
    end
  end
  grown = {}
  if flushGroundCoverGrids then flushGroundCoverGrids() end
end

-- Every frame while a land is on
function M.watch(dt)
  look = look - dt
  if stands and look <= 0 then
    look = 2
    shear()
  end
end

-- the roads painted on the map ----------------------------------------------------------------

local unseen = {} -- ids of those that are out of sight

local function hideRoads(inside)
  for _, road in ipairs(util.objectsOf('DecalRoad', pace)) do
    local near = false
    if road.hidden ~= true and road:getEdgeCount() > 0 then util.walkRoad(road, 15, function(x, y) near = near or inside(x, y) end) end
    if near then
      road.hidden = true
      unseen[#unseen + 1] = road:getId()
    end
    pace()
  end
end

local function showRoads()
  for _, id in ipairs(unseen) do
    local road = scenetree.findObjectById(id)
    if road then road.hidden = false end
  end
  unseen = {}
end

-- from outside --------------------------------------------------------------------------------

local function clear()
  stands = false
  regrow()
  showRoads()
  alive.clear()
  local back = clearing.back('scene')
  return shapes.clear() or back
end

-- kind: which land, see land.lua. taken(x, y): what the mod has built there stays, as the jump. The work is left to update()
function M.start(kind, taken)
  clear()
  M.info, M.problem, M.busy, M.waiting = nil, nil, true, false
  local d = drive()
  job = coroutine.create(function()
    for name, file in pairs(FILES) do
      if not scenetree.findObject(name) then loadJsonMaterialsFile(file) end
      if not scenetree.findObject(name) then error('the game did not load ' .. file) end
    end
    terrain = core_terrain.getTerrain()
    -- the trees and things of the map beside the way go. What the car was on or touched stays
    local open = squares(CELL)
    local points = d.points
    for i = 1, #points - 3, 40 do open.disc(points[i], points[i + 1], CLEAR, function(key) open[key] = true end) pace() end
    forest.keepFree('scene', function(x, y) return open.get(x, y) and not taken(x, y) or false end)
    M.waiting = true
    while forest.working() do coroutine.yield() end
    M.waiting = false
    local kept = placed.ids()
    for _, obj in ipairs(util.objectsOf('TSStatic')) do
      local id, b = obj:getId(), obj:getWorldBox()
      local lo, hi = b.minExtents, b.maxExtents
      local ax, ay, az, bx, by, bz = lo.x - 2.5, lo.y - 2.5, lo.z - 1.5, hi.x + 2.5, hi.y + 2.5, hi.z + 1.5
      for i = 1, #points - 3, 4 do
        local x, y, z = points[i], points[i + 1], points[i + 2]
        if x > ax and x < bx and y > ay and y < by and z > az and z < bz then kept[id] = true break end
      end
    end
    pace()
    if clearing.take('scene', function(x, y, corner) return corner or open.get(x, y) and not taken(x, y) or false end, terrain, kept, pace) > 0 then util.reload() end
    for _ = 1, 10 do coroutine.yield() end
    hideRoads(open.get)
    local way = wayOf(d)
    if not way[1] then error('the drive is too short') end
    local info = land.build(shapes, kind, way, d.hits, function(x, y, z)
      if not terrain then return ground(x, y, z + 60) end
      from:set(x, y, 0)
      return terrain:getHeight(from) or -1000
    end, taken, alive.smoke)
    util.reload()
    M.info, stands, look = info, true, 0
    log('I', 'endlessRoads', string.format('scene: land %d along %d m, %d squares, %d volcanoes, %d meshes, %d roads and %d things of the map out of sight', kind, d.metres or 0, info.squares, info.tops, shapes.count(), #unseen, clearing.count))
  end)
end

-- One frame of work. Returns an error, or nil
function M.update()
  if not job then return end
  sliceEnd = clock() + SLICE
  local ok, err = coroutine.resume(job)
  if ok and coroutine.status(job) ~= 'dead' then return end
  job, M.busy, M.waiting, M.changed = nil, false, false, true
  if not ok then M.problem = 'The land could not be built, see the error above.' end
  if not stands then
    if clear() then util.reload() end
    forest.release('scene')
  end
  return not ok and tostring(err) or nil
end

function M.stop(leaving)
  job, M.busy, M.waiting, M.info, M.problem = nil, false, false, nil, nil
  if clear() and not leaving then util.reload() end
  if not leaving then forest.release('scene') end
end

-- Puts the car where the recording began
function M.toStart()
  local d, car = drive(), be:getPlayerVehicle(0)
  if not d or not car or M.busy or M.recording then return end
  local p, i = d.points, 5
  while p[i + 4] and (p[i] - p[1]) ^ 2 + (p[i + 1] - p[2]) ^ 2 < 9 do i = i + 4 end
  spawn.safeTeleport(car, vec3(p[1], p[2], p[3] + 0.4), quatFromDir(vec3(p[i] - p[1], p[i + 1] - p[2], 0), vec3(0, 0, 1)), nil, nil, false)
end

-- Shows the replay of the game: the same drive, in what stands there now
function M.play()
  local d = drive()
  M.problem, M.changed = nil, true
  if not d or M.recording then return end
  if not d.replay or not FS:fileExists(d.replay) then M.problem = M.NO_REPLAY return end
  local ok, result = pcall(function() return core_replay.loadFile(d.replay) end)
  if not ok or type(result) == 'table' and result.success == false then
    M.problem = 'The game could not play it: ' .. tostring(ok and result.message or result)
  end
end

function M.onLevelEnd()
  if rec then M.finish() end
  M.stop(true)
  terrain = nil
end

function M.meshes() return shapes.names() end -- for meter.lua

return M
