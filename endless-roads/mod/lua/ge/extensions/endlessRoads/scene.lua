-- Endless Roads: another scene round the very same drive.
--
-- The player presses Record and drives. The game records its own replay of it, and here the way of the car is written down: where it went,
-- where it was in the air, how fast it took off, and where it hit something. Then a city is built along that way: a street exactly on the
-- ground the car drove on, pavements, houses, towers behind them. The street is only to be seen, the wheels run on the same ground as
-- before, so the drive stays what it was, also when the player drives it again himself. The replay shows the same jump in the new scene.
--
-- What the car touched stays, what else the map has there goes and comes back (clearing.lua, forest.lua). Nothing is lost.

local util = require('ge/extensions/endlessRoads/util')
local mesh = require('ge/extensions/endlessRoads/mesh')
local forest = require('ge/extensions/endlessRoads/forest')
local clearing = require('ge/extensions/endlessRoads/clearing')
local placed = require('ge/extensions/endlessRoads/placed')
local abs, atan2, ceil, cos, floor, max, min, pi, sin, sqrt = math.abs, math.atan2, math.ceil, math.cos, math.floor, math.max, math.min, math.pi, math.sin, math.sqrt

local M = {
  busy = false,      -- building
  waiting = false,   -- for the trees to go, forest.lua has to work first
  recording = false,
  info = nil,        -- { houses } of the city that stands
  problem = nil,
  changed = false,   -- something new for the panel
}

M.NONE = 'Get into a car first, then record.'
M.SHORT = 'That was too short. Record at least 30 m of driving.'
M.PLAYING = 'Stop the replay first.'
M.NO_REPLAY = 'The replay of this drive is not there any more. Record it again.'

local FILE = 'settings/endlessRoads_scenes.json'
local CITY, JUMP, BRIDGE = 'endlessRoads_city_', 'endlessRoads_jump_', 'endlessRoads_bridge_'
local FILES = { [CITY .. 'road'] = '/art/endlessRoads/city/main.materials.json', [JUMP .. 'lava'] = '/art/endlessRoads/jump/main.materials.json',
  [BRIDGE .. 'paper'] = '/art/endlessRoads/bridge/main.materials.json' }
local ROAD, WALK, SHOPS, CONCRETE, LAMP, STRIPE = CITY .. 'road', CITY .. 'walk', CITY .. 'shops', JUMP .. 'concrete', JUMP .. 'lamp', JUMP .. 'stripe'
local IRON, RUBBER, GLASS, BROWN, RED = BRIDGE .. 'iron', BRIDGE .. 'rubber', BRIDGE .. 'glass', BRIDGE .. 'brown', BRIDGE .. 'red'

local MOST = 3000          -- metres of a drive, then the recording stops by itself
local LEAST = 30
local EACH = 1.5           -- metres between two places that are written down
local JUMPED = 30          -- metres in one frame: the car was put somewhere else
local UP = 0.6             -- metres higher than it stands: the car is in the air
local FLIGHT, LEAP = 0.35, 5 -- seconds and metres of a jump that counts
local CRASH = 9            -- metres per second lost in a tenth of a second: it has hit something

local SLICE = 0.004        -- seconds of work per frame
local STEP = 2             -- metres between two places of the way when it is built
local ROW = 1.5            -- metres between two rows of the street
local STREET, KERB = 6, 10.5 -- half the width of the street, and up to the end of the pavement
local LIFT, STEP_UP = 0.06, 0.12 -- metres above the ground: the street, so no grass comes through, and the pavement above it
local STEEP = 1            -- as steep as this it is a wall
local DEEPEST = 8          -- metres down from one column to the next: the street ends there, as beside a bridge
local CLEAR = 62           -- metres to each side where the trees and things of the map go
local CELL, SKIN = 1, 0.8  -- metres of a square on the map of what is taken, and how far inside its walls a house takes them: so two can stand wall to wall
local COLUMNS = { -12.4, -8.25, -6, -4.5, -3, -1.5, 0, 1.5, 3, 4.5, 6, 8.25, 12.4 } -- the pavement goes on below the fronts
local FLOOR, SHOP = 3, 4.2 -- metres, height of a floor and of the shops

local shapes = mesh.new(CITY, { [CONCRETE] = 4 })
local part, quad, point, box, tube, emit = shapes.part, shapes.quad, shapes.point, shapes.box, shapes.tube, shapes.emit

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
    houses = M.info and M.info.houses, busy = M.busy, problem = M.problem }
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

-- The place `s` metres along the way between the places i - 1 and i
local function between(way, i, t)
  local a, b = way[i - 1], way[i]
  local tx, ty = a.tx + (b.tx - a.tx) * t, a.ty + (b.ty - a.ty) * t
  local l = max(0.01, sqrt(tx * tx + ty * ty))
  tx, ty = tx / l, ty / l
  return { x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t, z = a.z + (b.z - a.z) * t, s = a.s + (b.s - a.s) * t, tx = tx, ty = ty, nx = -ty, ny = tx, air = a.air and b.air }
end

-- A row across the way with the height of the ground below each column
local function rowAt(f)
  f.h = {}
  for k, q in ipairs(COLUMNS) do f.h[k] = ground(f.x + f.nx * q, f.y + f.ny * q, f.z + 2.5) end
  pace()
  return f
end

-- Rows close enough together that an edge, as the end of a ramp, is where it is
local function rowsOf(way)
  local rows = {}
  local MID = ceil(#COLUMNS / 2)
  local function step(a, b) return max(abs(a.h[MID] - b.h[MID]), abs(a.h[MID - 1] - b.h[MID - 1]), abs(a.h[MID + 1] - b.h[MID + 1])) end
  local function add(i, t0, a, t1, b, deep)
    if deep < 4 and step(a, b) > 0.5 * (b.s - a.s) + 0.2 then
      local t = (t0 + t1) / 2
      local m = rowAt(between(way, i, t))
      add(i, t0, a, t, m, deep + 1)
      add(i, t, m, t1, b, deep + 1)
    else
      rows[#rows + 1] = b
    end
  end
  for i, w in ipairs(way) do
    if w.cut then
      local r = rowAt(between(way, i + 1, 0))
      r.cut = true
      rows[#rows + 1] = r
    else
      local n = ceil((w.s - way[i - 1].s) / ROW)
      for k = 1, n do add(i, (k - 1) / n, rows[#rows], k / n, rowAt(between(way, i, k / n)), 0) end
    end
  end
  return rows
end

-- taken(x, y): something of ours stands there already, as the jump
local function street(rows, way, taken)
  -- where the way crosses itself there is one street, the first
  local first, last = squares(2), squares(2)
  for _, w in ipairs(way) do
    first.disc(w.x, w.y, STREET - 0.3, function(key)
      first[key] = first[key] or w.s
      last[key] = w.s
    end)
  end
  local FAR = 26 -- metres along the way: closer than that it is the same piece of street
  local n = #COLUMNS
  for _, r in ipairs(rows) do
    r.p, r.free = {}, {}
    for k, q in ipairs(COLUMNS) do r.p[k] = { r.x + r.nx * q, r.y + r.ny * q, r.h[k] } end
  end
  for i, r in ipairs(rows) do -- normals, so the asphalt is smooth
    local a, b = r.cut and r or rows[i - 1], rows[i + 1] and not rows[i + 1].cut and rows[i + 1] or r
    r.n = {}
    for k = 1, n do
      local l = max(0.3, b.s - a.s)
      local along = max(-1.5, min(1.5, (b.h[k] - a.h[k]) / l))
      local k0, k1 = max(1, k - 1), min(n, k + 1)
      local across = max(-1.5, min(1.5, (r.h[k1] - r.h[k0]) / (COLUMNS[k1] - COLUMNS[k0])))
      local size = sqrt(1 + along * along + across * across)
      r.n[k] = { -(r.tx * along + r.nx * across) / size, -(r.ty * along + r.ny * across) / size, 1 / size }
    end
    pace()
  end
  local function up(p, z) return { p[1], p[2], p[3] + z } end
  local since
  for i = 2, #rows do
    local a, b = rows[i - 1], rows[i]
    if not b.cut then
      if not shapes.origin() or a.cut or a.s - since > 110 then
        shapes.from({ a.x, a.y, a.z })
        since = a.s
      end
      for k = 1, n - 1 do
        local q0, q1 = COLUMNS[k], COLUMNS[k + 1]
        local p1, p2, p3, p4 = a.p[k], a.p[k + 1], b.p[k + 1], b.p[k]
        local mx, my = (p1[1] + p3[1]) / 2, (p1[2] + p3[2]) / 2
        local paved = q1 <= -STREET or q0 >= STREET
        local f, l = first.get(mx, my), last.get(mx, my)
        local other = f and (a.s - f > FAR or paved and l - a.s > FAR)
        local drop = max(abs(p1[3] - p2[3]), abs(p4[3] - p3[3]))
        local lowest = min(p1[3], p2[3], p3[3], p4[3])
        if not other and lowest > -900 and drop < DEEPEST and max(abs(p1[3] - p4[3]), abs(p2[3] - p3[3])) < 60 and not taken(mx, my) then
          local along, across = max(abs(p1[3] - p4[3]), abs(p2[3] - p3[3])) / max(0.1, b.s - a.s), drop / (q1 - q0)
          local steep = along > STEEP or across > STEEP
          local z = paved and LIFT + STEP_UP or LIFT
          local s0, s1 = a.s % 120, a.s % 120 + b.s - a.s
          local mat, ua, ub, uc, ud
          if steep then
            mat = CONCRETE
            if along > across then ua, ub, uc, ud = { q0 / 4, p1[3] / 4 }, { q1 / 4, p2[3] / 4 }, { q1 / 4, p3[3] / 4 }, { q0 / 4, p4[3] / 4 }
            else ua, ub, uc, ud = { s0 / 4, p1[3] / 4 }, { s0 / 4, p2[3] / 4 }, { s1 / 4, p3[3] / 4 }, { s1 / 4, p4[3] / 4 } end
          elseif paved then mat, ua, ub, uc, ud = WALK, { q0 / 4, s0 / 4 }, { q1 / 4, s0 / 4 }, { q1 / 4, s1 / 4 }, { q0 / 4, s1 / 4 }
          else mat, ua, ub, uc, ud = ROAD, { (q0 + 6) / 12, s0 / 12 }, { (q1 + 6) / 12, s0 / 12 }, { (q1 + 6) / 12, s1 / 12 }, { (q0 + 6) / 12, s1 / 12 } end
          local c1, c2, c3, c4 = up(p1, z), up(p2, z), up(p3, z), up(p4, z)
          if steep then quad(part(mat), c1, c2, c3, c4, ua, ub, uc, ud, along > across and a.tx * (p1[3] - p4[3]) or 0, along > across and a.ty * (p1[3] - p4[3]) or 0, 1)
          else quad(part(mat), c1, c2, c3, c4, ua, ub, uc, ud, 0, 0, 1, a.n[k], a.n[k + 1], b.n[k + 1], b.n[k]) end
          if paved then
            local inner = q1 <= -STREET and k + 1 or k
            if abs(COLUMNS[inner]) == STREET and not steep then -- the kerb
              local g, h = a.p[inner], b.p[inner]
              local way_ = COLUMNS[inner] > 0 and -1 or 1
              quad(part(CONCRETE), up(g, LIFT - 0.05), up(h, LIFT - 0.05), up(h, z), up(g, z), mesh.SPOT, mesh.SPOT, mesh.SPOT, mesh.SPOT, a.nx * way_, a.ny * way_, 0)
            end
            if not steep then
              local side = q0 >= STREET and 1 or -1
              b.free[side] = (b.free[side] or 0) + 1 -- both columns of the pavement are there
            end
          end
        end
      end
      emit()
      pace()
    end
  end
  emit(true)
end

-- houses --------------------------------------------------------------------------------------

-- The pictures of the fronts are 12 m wide and high. wide: what a front can be, so that no window is cut
local STYLES = {
  { mat = CITY .. 'brick', wide = { 12, 24 }, floors = { 3, 6 } },
  { mat = CITY .. 'stone', wide = { 12, 16, 20, 24 }, floors = { 4, 7 } },
  { mat = CITY .. 'panel', wide = { 12, 24 }, floors = { 5, 9 } },
  { mat = CITY .. 'glass', wide = { 16, 20, 24 }, floors = { 7, 13 } },
}

local function build(d, taken)
  local seed = floor(abs(d.points[1] * 7 + d.points[2] * 13)) % 9973 + 1
  local function rand(a, b) -- the same drive always gets the same city
    seed = (seed * 16807) % 2147483647
    return a + (b - a) * seed / 2147483647
  end
  local function pick(list) return list[min(#list, floor(rand(1, #list + 1)))] end

  local way = wayOf(d)
  local rows = rowsOf(way)
  shapes.soft(true) -- only to be seen: the wheels run on what was there before
  street(rows, way, taken)
  shapes.soft(false)

  local full = squares(CELL)
  for _, w in ipairs(way) do full.disc(w.x, w.y, KERB + 0.2, function(key) full[key] = true end) pace() end
  local sea
  for _, plane in ipairs(util.objectsOf('WaterPlane')) do sea = max(sea or -1000, plane:getPosition().z) end

  -- Is there room for a house? Its middle, the way its front runs, how wide and how deep it is. Returns the lowest and the highest ground below it
  local function room(x, y, tx, ty, wide, deep, top)
    local nx, ny = -ty, tx
    local cells, low, high = {}, 1000000, -1000000
    local a, b = ceil(wide), ceil(deep)
    for i = 0, a do
      for k = 0, b do
        local u, v = (wide - 2 * SKIN) * (i / a - 0.5), (deep - 2 * SKIN) * (k / b - 0.5)
        local px, py = x + tx * u + nx * v, y + ty * u + ny * v
        local key = full.key(px, py)
        if full[key] or taken(px, py) then return nil end
        cells[#cells + 1] = key
      end
    end
    for i = -1, 1 do
      for k = -1, 1 do
        local u, v = wide / 2 * i, deep / 2 * k
        local h = ground(x + tx * u + nx * v, y + ty * u + ny * v, top + 40)
        low, high = min(low, h), max(high, h)
      end
    end
    if low < -900 or sea and low < sea then return nil end
    pace()
    return low, high, cells
  end

  local houses = 0
  -- side: 1 when the house is to the left of the way. street: the height of the pavement in front of it. shop: with shops below
  local function house(x, y, tx, ty, side, wide, deep, street_, low, floors, style, shop)
    local f = { x = x, y = y, tx = tx, ty = ty, nx = -ty, ny = tx }
    local z0 = street_ + (shop and SHOP or 0)
    local z1 = z0 + floors * FLOOR
    local o = shapes.origin()
    if not o or (o[1] - x) ^ 2 + (o[2] - y) ^ 2 > 90 * 90 then shapes.from({ x, y, street_ }) end -- some houses together, that is quicker to draw
    local W, D = wide / 2, deep / 2
    -- a wall seen from outside, from its left end to its right
    local function wall(mat, a, b, za, zb, long, tile, u, va, vb)
      local mx, my = (a[1] + b[1]) / 2 - x, (a[2] + b[2]) / 2 - y
      quad(part(mat), { a[1], a[2], za }, { b[1], b[2], za }, { b[1], b[2], zb }, { a[1], a[2], zb }, { u, va }, { u + long / tile, va }, { u + long / tile, vb }, { u, vb }, mx, my, 0)
    end
    local function round(w, d_, fn) -- its four walls: the front first
      local c = { point(f, -side * d_, -side * w, 0), point(f, -side * d_, side * w, 0), point(f, side * d_, side * w, 0), point(f, side * d_, -side * w, 0) }
      -- the front looks at the way: from there its left end is behind when the house stands to the left
      for i = 1, 4 do fn(c[i], c[i % 4 + 1], i % 2 == 1 and 2 * w or 2 * d_, i == 1) end
    end
    round(W, D, function(a, b, long, front)
      if low - 1 < street_ then wall(CONCRETE, a, b, low - 1, street_, long, 4, 0, (low - 1) / 4, street_ / 4) end
      if shop and front then wall(SHOPS, a, b, street_, z0, long, 16, floor(rand(0, 4)) / 4, 0.002, 0.998)
      elseif shop then wall(CONCRETE, a, b, street_, z0, long, 4, 0, 0, SHOP / 4) end
      wall(style.mat, a, b, z0, z1, long, 12, 0, 0, floors * FLOOR / 12)
    end)
    local top = part(CONCRETE)
    if shop then box(top, f, 0, 0, z0 - 0.12, z0 + 0.16, deep + 0.7, wide + 0.1, 3) end
    box(top, f, 0, 0, z1, z1 + 0.8, deep + 0.5, wide + 0.5, 3)
    local roof = z1 + 0.8
    if style.mat == CITY .. 'glass' and floors > 9 then -- a smaller block on top
      local n = 2 + floor(rand(0, 3))
      local w, d_ = W - 2, D - 2
      round(w, d_, function(a, b, long) wall(style.mat, a, b, roof, roof + n * FLOOR, long, 12, 0, 0, n * FLOOR / 12) end)
      roof = roof + n * FLOOR
      box(part(CONCRETE), f, 0, 0, roof, roof + 0.4, 2 * d_ + 0.3, 2 * w + 0.3, 3)
      roof = roof + 0.4
      tube(part(IRON), { point(f, 0, 0, roof), point(f, 0, 0, roof + 7) }, { 0.14, 0.05 }, 5, f.nx, f.ny)
      box(part(RED), f, 0, 0, roof + 7, roof + 7.3, 0.3, 0.3, 3)
    elseif style.mat == CITY .. 'brick' and rand(0, 1) < 0.5 then -- a water tank
      local a, b = rand(-D / 3, D / 3), rand(-W / 2, W / 2)
      for i = -1, 1, 2 do for k = -1, 1, 2 do box(part(IRON), f, a + i * 0.9, b + k * 0.9, roof, roof + 2, 0.16, 0.16, 0) end end
      shapes.turned(part(BROWN), f, a, b, roof + 1.9, { { 0.05, 0 }, { 1.4, 0.05 }, { 1.4, 2.5 }, { 0.05, 3.4 } }, 10)
    end
    for _ = 1, floor(rand(1, 4)) do -- machines on the roof
      if roof == z1 + 0.8 then
        local w, l, h = rand(1.2, 2.6), rand(1.4, 3), rand(0.8, 1.8)
        box(part(CONCRETE), f, rand(-D + 2, D - 2), rand(-W + 2, W - 2), roof, roof + h, w, l, 2)
      end
    end
    emit()
    houses = houses + 1
  end

  -- Along the way: rows of houses on both sides. offset: from the middle of the way to the front. gap(): metres to the next one
  local function line(offset, deepest, gap, make)
    for side = -1, 1, 2 do
      local i, s = 2, 0
      local at = way[1] and way[1].s or 0
      while way[i] do
        while way[i] and way[i].s < at do i = i + 1 end
        local w = way[i]
        if not w then break end
        local o = make()
        local mid = i
        while way[mid + 1] and not way[mid + 1].cut and way[mid].s < at + o.wide / 2 do mid = mid + 1 end
        local c = way[mid]
        local done
        for _, try in ipairs({ { deepest, 0 }, { deepest, 1.5 }, { deepest - 4, 0 }, { deepest - 4, 3 }, { 10, 1.5 }, { 10, 5 } }) do -- how deep, how far back
          local deep = try[1]
          local off = (offset + try[2] + deep / 2) * side
          local x, y = c.x + c.nx * off, c.y + c.ny * off
          local top = ground(c.x + c.nx * side * 8, c.y + c.ny * side * 8, c.z + 2.5)
          if top < -900 then top = c.z end
          top = max(top, c.z - 6) + LIFT + STEP_UP -- where the way is a bridge or in the air
          if c.air then top = max(ground(x, y, c.z + 40), c.z - 60) + 0.3 end
          local low, high, cells = room(x, y, c.tx, c.ty, o.wide, deep, top)
          if low and top - low < 45 then
            local shop = o.shop and high < top + 1.5
            local floors = max(o.floors, ceil((high - top + 7) / FLOOR))
            if floors < 40 then
              for _, key in ipairs(cells) do full[key] = true end
              house(x, y, c.tx, c.ty, side, o.wide, deep, top, low, floors, o.style, shop)
              done = true
            end
            break
          end
        end
        at = at + (done and o.wide + gap() or 3)
        s = s + 1
        pace()
      end
    end
  end

  local function choose() return STYLES[1 + floor(rand(0, 1) ^ 1.3 * 3.99)] end
  local count = 0
  line(KERB + 0.3, 16, function()
    count = count + 1
    return count % 4 == 0 and 9 or 0.05 -- a side street now and then
  end, function()
    local style = choose()
    return { style = style, wide = pick(style.wide), floors = floor(rand(style.floors[1], style.floors[2] + 1)), shop = true }
  end)
  line(KERB + 34, 20, function() return rand(7, 18) end, function()
    local style = STYLES[floor(rand(2, 5))]
    return { style = style, wide = pick(style.wide), floors = floor(rand(9, 18)) }
  end)
  emit(true)
  shapes.soft(true) -- nobody gets there
  line(KERB + 95, 24, function() return rand(28, 60) end, function()
    local style = STYLES[floor(rand(3, 5))]
    return { style = style, wide = 24, floors = floor(rand(16, 32)) }
  end)

  emit(true)
  shapes.soft(false)

  -- lamps and parked cars, on the pavement
  local COLOURS = { RED, BRIDGE .. 'white', BRIDGE .. 'blue', IRON, BRIDGE .. 'neon', BRIDGE .. 'gold', BRIDGE .. 'white' }
  local function lamp(r, side)
    local q, z = 6.7 * side, r.h[side == 1 and 11 or 3] + LIFT
    box(part(CONCRETE), r, q, 0, z - 0.6, z + 0.5, 0.45, 0.45, 2)
    tube(part(IRON), { point(r, q, 0, z), point(r, q, 0, z + 6.6), point(r, q - 0.5 * side, 0, z + 7.3), point(r, q - 2 * side, 0, z + 7.5) }, { 0.11, 0.08, 0.07, 0.06 }, 6, r.tx, r.ty)
    box(part(LAMP), r, q - 2 * side, 0, z + 7.34, z + 7.45, 1, 0.36, 3)
  end
  local function parked(r, side, slope)
    local q, z = 7.35 * side, max(r.h[side == 1 and 11 or 3], r.h[side == 1 and 12 or 2]) + LIFT + STEP_UP
    shapes.tilt(r, 0, z, atan2(slope, 1))
    local paint, van = part(pick(COLOURS)), rand(0, 1) < 0.25
    local function ring(l0, l1, w, h) return { point(r, q - w, l0, h), point(r, q + w, l0, h), point(r, q + w, l1, h), point(r, q - w, l1, h) } end
    shapes.hull(paint, ring(-2.15, 2.15, 0.86, z + 0.26), ring(-2.2, 2.2, 0.9, z + 0.62), 1)
    shapes.hull(paint, ring(-2.2, 2.2, 0.9, z + 0.62), ring(-2.1, 2.05, 0.84, z + 0.9), 2)
    if van then
      shapes.hull(paint, ring(-2.1, 1.4, 0.84, z + 0.9), ring(-2.0, 0.9, 0.76, z + 1.85), 2)
      shapes.hull(part(RUBBER), ring(0.95, 1.46, 0.7, z + 1), ring(0.7, 1.02, 0.66, z + 1.7), 2)
    else
      shapes.hull(part(RUBBER), ring(-1.7, 0.95, 0.8, z + 0.88), ring(-1.1, 0.25, 0.64, z + 1.38), 2)
      shapes.hull(paint, ring(-1.14, 0.29, 0.66, z + 1.36), ring(-1.05, 0.2, 0.62, z + 1.43), 2)
    end
    for i = -1, 1, 2 do
      for k = -1, 1, 2 do tube(part(RUBBER), { point(r, q + 0.66 * i, 1.35 * k, z + 0.33), point(r, q + 0.67 * i, 1.35 * k, z + 0.33), point(r, q + 0.9 * i, 1.35 * k, z + 0.33), point(r, q + 0.91 * i, 1.35 * k, z + 0.33) }, { 0.02, 0.33, 0.33, 0.02 }, 10, r.tx, r.ty) end
      box(part(LAMP), r, q + 0.6 * i, 2.18, z + 0.6, z + 0.74, 0.36, 0.08, 3)
      box(part(RED), r, q + 0.6 * i, -2.18, z + 0.6, z + 0.76, 0.36, 0.08, 3)
    end
    shapes.tilt()
  end
  if rows[1] then shapes.from({ rows[1].x, rows[1].y, rows[1].z }) end
  local next_, k = rows[1] and rows[1].s + 8 or 0, 0
  local near
  for i = 4, #rows - 3 do
    local r = rows[i]
    if r.cut then next_ = r.s + 8 end
    if r.s >= next_ then
      next_, k = r.s + 11, k + 1
      if not near or r.s - near > 110 then
        shapes.from({ r.x, r.y, r.z })
        near = r.s
      end
      local side = k % 4 < 2 and 1 or -1
      -- both columns of the pavement have to be there, in this row and in those beside it
      local sound = not r.air and not rows[i + 3].air and not rows[i - 3].air
      for j = i - 2, i + 2 do if (rows[j].free[side] or 0) < 2 or rows[j].cut then sound = false end end
      if sound then
        local slope = (rows[i + 2].h[side == 1 and 11 or 3] - rows[i - 2].h[side == 1 and 11 or 3]) / max(1, rows[i + 2].s - rows[i - 2].s)
        if k % 2 == 1 then lamp(r, side) elseif rand(0, 1) < 0.7 and abs(slope) < 0.4 then parked(r, side, slope) end
      end
      emit()
      pace()
    end
  end
  -- where the car hit something there is something: a column of concrete
  for i = 1, #d.hits - 4, 5 do
    local f = { x = d.hits[i], y = d.hits[i + 1], tx = d.hits[i + 3], ty = d.hits[i + 4], nx = -d.hits[i + 4], ny = d.hits[i + 3] }
    local z = ground(f.x, f.y, d.hits[i + 2] + 2)
    if z > -900 and not taken(f.x, f.y) then
      shapes.from({ f.x, f.y, z })
      shapes.turned(part(CONCRETE), f, 0, 0, z - 0.8, { { 0.7, 0 }, { 0.7, 1.1 }, { 0.55, 1.2 }, { 0.55, 3.6 }, { 0.72, 3.7 }, { 0.72, 3.9 }, { 0.05, 4.3 } }, 14)
      shapes.turned(part(STRIPE), f, 0, 0, z, { { 0.57, 1.2 }, { 0.57, 2 } }, 14)
    end
  end
  emit(true)
  return { houses = houses }
end

-- the grass of the map ------------------------------------------------------------------------

-- It would grow through the street, so there is none while the city stands: its GroundCover objects may plant nothing. This is what the editor does too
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

-- Every frame while the city is on
function M.watch(dt)
  look = look - dt
  if stands and look <= 0 then
    look = 2
    shear()
  end
end

-- from outside --------------------------------------------------------------------------------

local function clear()
  stands = false
  regrow()
  local back = clearing.back('scene')
  return shapes.clear() or back
end

-- taken(x, y): what the mod has built there stays, as the jump. The work is left to update()
function M.start(taken)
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
    local open = squares(8)
    local points = d.points
    for i = 1, #points - 3, 16 do open.disc(points[i], points[i + 1], CLEAR, function(key) open[key] = true end) pace() end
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
    if clearing.take('scene', function(x, y, corner) return corner or open.get(x, y) and not taken(x, y) or false end, terrain, kept, pace) > 0 then be:reloadCollision() end
    for _ = 1, 10 do coroutine.yield() end
    local info = build(d, taken)
    be:reloadCollision()
    M.info, stands, look = info, true, 0
    log('I', 'endlessRoads', string.format('scene: a city along %d m, %d houses, %d meshes, %d things of the map out of the way', d.metres or 0, info.houses, shapes.count(), clearing.count))
  end)
end

-- One frame of work. Returns an error, or nil
function M.update()
  if not job then return end
  sliceEnd = clock() + SLICE
  local ok, err = coroutine.resume(job)
  if ok and coroutine.status(job) ~= 'dead' then return end
  job, M.busy, M.waiting, M.changed = nil, false, false, true
  if not ok then M.problem = 'The city could not be built, see the error above.' end
  if not stands then
    if clear() then be:reloadCollision() end
    forest.release('scene')
  end
  return not ok and tostring(err) or nil
end

function M.stop(leaving)
  job, M.busy, M.waiting, M.info, M.problem = nil, false, false, nil, nil
  if clear() and not leaving then be:reloadCollision() end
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

return M
