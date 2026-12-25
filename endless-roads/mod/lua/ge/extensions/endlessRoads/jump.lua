-- Endless Roads: the big jump, over trains or lorries that stand side by side above lava.
--
-- It begins where the car stands when the player presses the button, and goes where its nose points. The ground ahead is measured
-- with rays, and the whole scene is built to fit: a smooth run-up over the rough ground, the ramp, at the edge of a cliff if there
-- is one far enough ahead, the trains, and a wide wavy road that slopes away under the flying car and leads down to the bottom
-- (course.lua), with burnt land and lava below it (burnt.lua). How long the gap is follows from the number of trains, the speed on
-- the sign from the gap. Nothing of the map is lost. Trees that stand there are taken out and come back with forest.release(), houses
-- and other things with clearing.back().

local util = require('ge/extensions/endlessRoads/util')
local mesh = require('ge/extensions/endlessRoads/mesh')
local trains = require('ge/extensions/endlessRoads/trains')
local forest = require('ge/extensions/endlessRoads/forest')
local course = require('ge/extensions/endlessRoads/course')
local burnt = require('ge/extensions/endlessRoads/burnt')
local clearing = require('ge/extensions/endlessRoads/clearing')
local placed = require('ge/extensions/endlessRoads/placed')
local lively = require('ge/extensions/endlessRoads/alive')
local repair = require('ge/extensions/endlessRoads/repair')
local abs, ceil, floor, max, min, pi, sqrt = math.abs, math.ceil, math.floor, math.max, math.min, math.pi, math.sqrt

local M = {
  busy = false,     -- still measuring or building
  waiting = false,  -- for the trees to go, forest.lua has to work first
  info = nil,       -- { gap, speed, high, run, long, down, best } of the jump that stands
  problem = nil,    -- why there is none, for the panel
  changed = false,  -- something new for the panel
}

local MESH, BRIDGE = 'endlessRoads_jump_', 'endlessRoads_bridge_'
local FILES = { [MESH .. 'lava'] = '/art/endlessRoads/jump/main.materials.json', [BRIDGE .. 'paper'] = '/art/endlessRoads/bridge/main.materials.json' }
local SIGNS, LAVA, LAMP = MESH .. 'signs', MESH .. 'lava', MESH .. 'lamp'
local GROUND = { road = MESH .. 'road', line = MESH .. 'line', barrier = MESH .. 'barrier', dirt = MESH .. 'dirt', rock = MESH .. 'rock', crust = MESH .. 'crust', lava = LAVA,
  hazard = MESH .. 'hazard', block = BRIDGE .. 'block', stone = BRIDGE .. 'stone', iron = BRIDGE .. 'iron', wood = BRIDGE .. 'wood', dark = BRIDGE .. 'rubber', red = BRIDGE .. 'red' }
local BLOCK, STONE, RACE, IRON, WHITE, RED, RUBBER = BRIDGE .. 'block', BRIDGE .. 'stone', BRIDGE .. 'race', BRIDGE .. 'iron', BRIDGE .. 'white', BRIDGE .. 'red', BRIDGE .. 'rubber'
local CONCRETE, STEEL, PIT = MESH .. 'concrete', MESH .. 'steel', MESH .. 'pit'

-- The run-up and the ramp. road, its picture is `tile` metres long. kerb: beside it. side: 'rail' a guardrail, 'plate' a wall of `wall`, `high` metres high and `thick` metres thick.
-- under, pillar: what carries it, 'column' of concrete or 'tower' of steel. arrow: those on the ramp. solid: metres up to which it stands on the ground
local TRACKS = {
  { road = MESH .. 'strip', kerb = MESH .. 'kerb', tile = 12, side = 'rail', high = 0.84, thick = 0.45, under = CONCRETE, pillar = 'column', arrow = WHITE, solid = 7 }, -- a race track
  { road = MESH .. 'deck', wall = MESH .. 'deck', tile = 12, side = 'plate', high = 0.75, thick = 0.24, under = CONCRETE, pillar = 'tower', arrow = RED, solid = 2.2 }, -- plates of steel on a red lattice
}

local SLICE = 0.004       -- seconds of work per frame
local STEP = 2            -- metres between two measured heights
local RUN = 420           -- metres of run-up at most, when there is no cliff
local BACK = 8            -- metres of road behind the middle of the car: the jump begins where it stands
local STEEP = { 0.12, 0.2, 0.3 } -- of the run-up: the first that will do
local LIFT = 0.45         -- metres above the highest stone, so no grass comes through
local TAN, ROUND = 0.17, 260 -- the ramp: how steep it ends, and the radius of its curve in metres
local TALL = 45           -- metres of straight ramp at most, for a place where the ground ahead is high
local BEFORE, AFTER = 5, 6 -- metres from the ramp to the first train and from the last one to the landing
local DROP = 1.2          -- metres from the end of the ramp down to the landing
local CLEAR = 0.7         -- metres from the roof of a train up to the landing
local FALL = { 0.23, 0.29, 0.36 } -- the way down after it: how steep, the first that comes to the ground
local DOWN_STEEP = 0.26   -- and how steep it follows the ground there
local MOST = 680 -- metres of it at most, course.least() at least: it goes on as long as there is something further down
local HALF = 6            -- half the width of the run-up
local DEEP = 1.1          -- metres, how thick the road is where it stands on pillars
local GRAVITY, DRAG = 9.81, 1.07

M.HILL = 'The ground ahead is too high here. Turn the car to where it goes down, or to flat ground.'
M.HERE = 'The car stands on the jump. Drive down to the ground first.'
M.NONE = 'Stop the car where the start should be, with its nose to where you want to jump.'

local shapes = mesh.new(MESH, { [BLOCK] = 4, [GROUND.rock] = 5, [GROUND.crust] = 6, [CONCRETE] = 4, [GROUND.hazard] = 3 })
local part, quad, point, box, beam, tube, emit = shapes.part, shapes.quad, shapes.point, shapes.box, shapes.beam, shapes.tube, shapes.emit

local alive = lively.new(shapes, MESH)

local clock = os.clockhp or os.clock
local job, sliceEnd = nil, 0
local site = nil          -- the jump that stands, see plan()

local function pace()
  if job and coroutine.running() == job and clock() > sliceEnd then coroutine.yield() end
end
shapes.pace = pace

-- measuring -----------------------------------------------------------------------------------

local from, DOWN = vec3(0, 0, 0), vec3(0, 0, -1)
local terrain, sea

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

-- A frame across the way of the jump, `s` metres ahead of the car
local function frame(p, s, turn)
  local tx, ty = p.tx, p.ty
  local f = { x = p.x + tx * s, y = p.y + ty * s, tx = tx, ty = ty, nx = -ty, ny = tx }
  if turn == 0 then -- looks back
    f.tx, f.ty, f.nx, f.ny = -tx, -ty, ty, -tx
  elseif turn then f.tx, f.ty, f.nx, f.ny = -ty * turn, tx * turn, -tx * turn, -ty * turn -- the trains stand across
  end
  return f
end

-- The highest ground across the way, `half` metres to both sides
local function highest(p, s, half, z)
  local x, y, h = p.x + p.tx * s, p.y + p.ty * s, -1000
  local n = ceil(half / 1.5)
  for i = -n, n do
    local q = half * i / n
    h = max(h, ground(x - p.ty * q, y + p.tx * q, z))
  end
  pace()
  return h
end

-- The lowest line above the heights h[a] to h[b] that is nowhere steeper than `steep`
local function over(h, a, b, steep)
  local p = {}
  for i = a, b do p[i] = h[i] end
  for i = a + 1, b do p[i] = max(p[i], p[i - 1] - steep * STEP) end
  for i = b - 1, a, -1 do p[i] = max(p[i], p[i + 1] - steep * STEP) end
  return p
end

-- Rounds the corners of the line p[a] to p[b] over `w` places to both sides, and keeps it above h
local function round(p, h, a, b, w)
  local q, low, most = {}, {}, {}
  local function mean(of, i)
    local sum, reach = 0, min(w, i - a, b - i)
    for k = i - reach, i + reach do sum = sum + of[k] end
    return sum / (2 * reach + 1)
  end
  for i = a, b do
    q[i] = mean(p, i)
    low[i] = max(0, h[i] - q[i])
  end
  for i = a, b do
    most[i] = 0
    for k = max(a, i - w), min(b, i + w) do most[i] = max(most[i], low[k]) end
  end
  for i = a, b do q[i] = max(h[i], q[i] + mean(most, i)) end
  return q
end

-- Where the ground breaks off ahead of the car, between `a` and `b` metres from it, or nil
local function edgeAhead(near, a, b)
  local function drop(i, d) return near(i + d / 2) < near(i) - 3 end
  for i = ceil(a / STEP), floor(b / STEP) do
    if drop(i, 6) and drop(i, 14) and drop(i, 20) then
      local k = i
      while near(k + 1) > near(k) - 0.7 do k = k + 1 end
      return k * STEP
    end
  end
end

-- One try for the jump: the run-up begins under the car. p: what is known of it. edge: where the cliff is, or nil.
-- length: metres of run-up up to the ramp, without a cliff. steep: of the run-up, at most.
-- near(i), wide(i): the highest ground i * STEP metres ahead of the car, across the run-up and across the way down
local function try(p, near, wide, edge, length, steep)
  local a, n = -BACK / STEP, ceil((edge and max(edge, length) or length) / STEP) + 6
  local h = {}
  for i = a, n do h[i] = near(i) end
  local line = over(h, a, n, steep)
  if line[a] - h[a] > 0.8 then return nil, M.HILL end
  line = round(line, h, a, n, 8)
  local function runAt(s) -- height and slope of the run-up
    local i = max(a, min(n - 1, floor(s / STEP)))
    return line[i] + (line[i + 1] - line[i]) * (s / STEP - i) + LIFT, (line[i + 1] - line[i]) / STEP
  end
  local function ahead(b, c, of) -- the highest ground from b to c
    local v = -1000
    for i = floor(b / STEP), ceil(c / STEP) do v = max(v, (of or wide)(i)) end
    return v
  end

  -- the ramp. The higher the ground ahead, the longer it is. At a cliff it ends at the edge, or further out if there is no room for the run-up.
  local high = trains.HIGH[p.what]
  local long, foot, lip, top, slope, curve = 36, nil, nil, nil, nil, nil
  for _ = 1, 8 do
    lip = edge and max(edge - 0.5, length + long) or length + long
    foot = lip - long
    local z
    z, slope = runAt(foot)
    slope = max(-steep, min(0.2, slope))
    curve = ROUND * (TAN - slope)
    local need = max(ahead(lip + 3, lip + p.gap) + 0.9 + high + CLEAR, ahead(lip + p.gap, lip + p.gap + 8) + LIFT) + DROP
    for d = 8, 120, 8 do need = max(need, ahead(lip + p.gap + d - 4, lip + p.gap + d + 4) + LIFT + DROP - DOWN_STEEP * d) end
    local rise = slope * curve + curve ^ 2 / (2 * ROUND)
    local straight = max(4, (need - z - rise) / TAN)
    if straight > TALL then return nil, M.HILL end
    long, top = curve + straight, z + rise + TAN * straight
    p.foot, p.footZ = foot, z
  end
  lip = foot + long
  p.lip, p.top, p.start, p.edge = lip, top, -BACK, edge

  -- its road: { s, z }
  p.run = {}
  local function add(list, s, z) list[#list + 1] = { s = s, z = z } end
  local steps = floor((foot - p.start) / 4)
  for i = 0, steps - 1 do
    local s = p.start + i * 4
    local z, t = runAt(s), min(1, i / 3)
    add(p.run, s, z * t + (h[a] + 0.04) * (1 - t)) -- it grows out of the ground
  end
  steps = ceil(long / 2)
  for i = 0, steps do
    local d = long * i / steps
    local c = min(d, curve)
    local z = p.footZ + slope * c + c * c / (2 * ROUND) + TAN * (d - c)
    if near(floor((foot + d) / STEP + 0.5)) > z - 0.1 then return nil, M.HILL end
    add(p.run, foot + d, z)
  end

  -- the way down: straight down to the ground, then along it to where it goes no further down
  local s0, z0, least = lip + p.gap, top - DROP, course.least(p.plain)
  local under = {}
  for i = -8, MOST / STEP + 8 do under[i] = i < 0 and -1000 or ahead(s0 + i * STEP - 1, s0 + i * STEP + 1) + LIFT end
  local want, last
  for _, tan in ipairs(FALL) do
    want = {}
    for i = -8, MOST / STEP + 8 do want[i] = z0 - tan * i * STEP end
    local floorLine = over(under, 0, MOST / STEP + 8, DOWN_STEEP)
    for i = 0, MOST / STEP + 8 do want[i] = max(want[i], floorLine[i]) end
    want = round(want, under, -8, MOST / STEP + 8, 8)
    local low = 0
    last, p.ends = MOST / STEP, false
    for i = 0, MOST / STEP do
      low = want[i] - under[i] < 0.6 and low + 1 or 0
      p.ends = low >= 8 and (i == MOST / STEP or i * STEP >= least and want[i] - want[min(MOST / STEP, i + 20)] < 2.5)
      if p.ends then
        last = i
        break
      end
    end
    if p.ends then break end
  end
  p.first, p.long = s0, last * STEP
  local function line_(d)
    local i = max(0, min(last - 1, floor(d / STEP)))
    local z = want[i] + (want[i + 1] - want[i]) * (d / STEP - i)
    local t = p.ends and max(0, 1 - (p.long - d) / 10) or 0
    return z * (1 - t) + (under[last] - LIFT + 0.04) * t
  end
  p.surface = course.shape(line_, p.long, p.ends, p.plain)
  p.stop, p.down = s0 + p.long, z0 - line_(p.long)

  p.rails = z0 - CLEAR - high
  local floorZ = p.rails
  for i = ceil((lip + 4) / STEP), floor(s0 / STEP) do floorZ = min(floorZ, max(sea or -1000, wide(i))) end
  p.deep = floorZ < -900 and 0 or top - floorZ
  return p
end

-- Everything about the jump from its place. at: { x, y, z, tx, ty }, where the car stands. count: how many things of kind `what`, 1 trains, 2 lorries
local function plan(at, what, count, track)
  local base = { x = at[1], y = at[2], z = at[3], tx = at[4], ty = at[5], what = what, count = count, track = TRACKS[track] or TRACKS[1] }
  base.gap = BEFORE + count * trains.PITCH[what] + AFTER
  base.plain = course.plain(base.gap)
  local x = base.gap + 8 -- the car comes down a little behind the start of the landing
  base.fast = sqrt(GRAVITY * x * x * (1 + TAN * TAN) / (2 * (x * TAN + DROP + 0.22 * 8))) -- metres per second
  base.speed = ceil(base.fast * 3.6 * DRAG / 5) * 5

  -- the heights, measured once. The rays come from a little above the highest ground up to there.
  local run, land, sky = {}, {}, {}
  local function near(i)
    if not run[i] then
      for k = i < 0 and -1 or 0, i, i < 0 and -1 or 1 do
        if not run[k] then
          run[k] = max(highest(base, k * STEP, HALF + 0.5, (sky[k - 1] or sky[k + 1] or base.z) + 6), sea and sea + 1 or -1000)
          sky[k] = max(run[k], sky[k - 1] or sky[k + 1] or base.z)
        end
      end
    end
    return run[i]
  end
  local function wide(i)
    if not land[i] then land[i] = max(highest(base, i * STEP, course.WIDE + 1, base.z + 30), sea and sea + 1 or -1000) end
    return land[i]
  end

  local least = max(70, base.fast ^ 2 / 9.5) -- for a fast car
  local best_ = min(RUN, max(120, base.fast ^ 2 / 6.6)) -- for the others
  local edge = edgeAhead(near, least + 20, best_ + 150)
  local tries = {}
  if edge then tries[1] = { edge, least } end
  if edgeAhead(near, -4, least + 20) then tries[#tries + 1] = { nil, least } end -- out over the edge, but not further than it must
  tries[#tries + 1] = { nil, best_ }
  tries[#tries + 1] = { nil, least }
  local problem
  for _, steep in ipairs(STEEP) do
    for _, t in ipairs(tries) do
      local p = {}
      for k, v in pairs(base) do p[k] = v end
      p, problem = try(p, near, wide, t[1], t[2], steep)
      if p then return p end
    end
  end
  return nil, problem
end

-- building ------------------------------------------------------------------------------------

local function low(p, f, off, z) return ground(f.x + f.nx * off, f.y + f.ny * off, z) end

-- One cell or more of the picture with the signs: columns and rows from 0
local function cells(column, row, wide, high)
  local u, v = 0.002, 0.004
  local l, r, t, b = (column + u * 16) / 16, (column + wide) / 16 - u, row / 8 + v, (row + high) / 8 - v
  return { l, b }, { r, b }, { r, t }, { l, t }
end

-- A sign that looks back along the frame, `mid` metres to the left of its middle
local function sign(f, mid, along, z, wide, high, ...)
  local a, b, c, d = cells(...)
  local w = wide / 2
  quad(part(SIGNS), point(f, mid + w, along, z), point(f, mid - w, along, z), point(f, mid - w, along, z + high), point(f, mid + w, along, z + high), a, b, c, d, -f.tx, -f.ty, 0)
end

-- A number, `high` metres high, then the cells of `unit`
local function number(f, mid, along, z, high, value, ...)
  local digits = tostring(value)
  local cell, unit = high / 2, select(3, ...) -- twice as high as wide
  local at = mid + cell * (#digits + unit) / 2
  for i = 1, #digits do
    sign(f, at - cell / 2, along, z, cell, high, tonumber(digits:sub(i, i)), 0, 1, 2)
    at = at - cell
  end
  sign(f, at - cell * unit / 2, along, z, cell * unit, high, ...)
end
local KMH, METRES = { 11, 0, 5, 2 }, { 10, 0, 1, 2 }

local KERB, RISE = 0.8, 0.05 -- metres, how wide a kerb is and how much higher its outer edge lies

-- The road between the places of a list, with its sides and what carries it.
-- walls: from which place on it has a guardrail or a wall. solid: down to the ground as long as it is not higher than this
local function road(p, list, half, walls, solid)
  local look = p.track
  local THICK, TILE = look.thick, look.tile
  local place = {}
  for i, a in ipairs(list) do
    local f = frame(p, a.s)
    local out = half + (i >= walls and THICK or 0)
    local l, r = low(p, f, out, a.z + 1), low(p, f, -out, a.z + 1)
    place[i] = { f = f, s = a.s, z = a.z, l = l, r = r, solid = a.z - min(l, r) < solid }
  end
  local SPOT = mesh.SPOT
  local inner = look.kerb and half - KERB or half
  local nextPillar = 0
  for i = 1, #place - 1 do
    local a, b = place[i], place[i + 1]
    if not shapes.origin() or floor(a.s / 120) ~= floor((a.s - 4) / 120) then shapes.from({ a.f.x, a.f.y, a.z }) end
    local v0, v1 = a.s / TILE, b.s / TILE
    quad(part(look.road), point(a.f, inner, 0, a.z), point(a.f, -inner, 0, a.z), point(b.f, -inner, 0, b.z), point(b.f, inner, 0, b.z), { 0, v0 }, { 1, v0 }, { 1, v1 }, { 0, v1 }, 0, 0, 1)
    local walled = i >= walls
    local out = half + (walled and THICK or 0)
    local solidHere = a.solid and b.solid
    for _, way in ipairs({ 1, -1 }) do
      local g0, g1 = way == 1 and a.l or a.r, way == 1 and b.l or b.r
      local z0, z1 = solidHere and min(g0, a.z) - 0.6 or a.z - DEEP, solidHere and min(g1, b.z) - 0.6 or b.z - DEEP
      local nx, ny = a.f.nx * way, a.f.ny * way
      local function strip(mat, o0, h0, o1, h1, u0, u1, ox, oy, oz, size) -- a band along the road, from one line to another. o: metres from the middle, h: above the road
        local s0, s1 = a.s / size, b.s / size
        quad(part(mat), point(a.f, o0 * way, 0, a.z + h0), point(a.f, o1 * way, 0, a.z + h1), point(b.f, o1 * way, 0, b.z + h1), point(b.f, o0 * way, 0, b.z + h0), { u0, s0 }, { u1, s0 }, { u1, s1 }, { u0, s1 }, ox, oy, oz)
      end
      local rim = look.kerb and RISE or 0
      if look.kerb then strip(look.kerb, half - KERB, 0, half, RISE, 0, 1, 0, 0, 1, 4) end
      if walled and look.side == 'rail' then -- a guardrail of steel on a ledge of concrete
        strip(look.under, half, rim, out, rim, 0, THICK / 4, 0, 0, 1, 4)
        local line = { { 0.16, 0.42 }, { 0.09, 0.47 }, { 0.09, 0.52 }, { 0.15, 0.575 }, { 0.15, 0.605 }, { 0.09, 0.66 }, { 0.09, 0.71 }, { 0.16, 0.76 } }
        for k = 2, #line do
          local o0, o1 = line[k - 1], line[k]
          strip(STEEL, half + o0[1], rim + o0[2], half + o1[1], rim + o1[2], 0.3, 0.5, -nx, -ny, (o1[1] - o0[1]) * 6, 4)
          strip(STEEL, half + o0[1] + 0.012, rim + o0[2], half + o1[1] + 0.012, rim + o1[2], 0.3, 0.5, nx, ny, (o0[1] - o1[1]) * 6, 4)
        end
        box(part(STEEL), a.f, (half + 0.24) * way, 0, a.z + rim - 0.05, a.z + rim + 0.74, 0.12, 0.09, 2)
        if i % 4 == 0 then box(part(i % 8 == 0 and RED or WHITE), a.f, (half + 0.1) * way, 0, a.z + rim + 0.78, a.z + rim + 0.86, 0.04, 0.12, 3) end -- cat's eyes
      elseif walled then -- a low wall of steel plates with a red bar on it
        local WALL = look.high - 0.1
        strip(look.wall, half, 0, half, WALL, 0.02, 0.05, -nx, -ny, 0, TILE)
        strip(look.wall, out, -0.45, out, WALL, 0.02, 0.05, nx, ny, 0, TILE)
        strip(STEEL, half, WALL, out, WALL, 0.3, 0.5, 0, 0, 1, 4)
        beam(part(RED), point(a.f, (half + THICK / 2) * way, 0, a.z + WALL + 0.08), point(b.f, (half + THICK / 2) * way, 0, b.z + WALL + 0.08), 0.2, 0.18, 3)
        box(part(STEEL), a.f, (half - 0.03) * way, 0, a.z, a.z + WALL, 0.06, 0.12, 3)
        for end_, c in pairs({ [i == walls and -1 or 0] = a, [i == #place - 1 and 1 or 0] = b }) do -- closed at both ends
          if end_ ~= 0 then quad(part(STEEL), point(c.f, half * way, 0, c.z), point(c.f, out * way, 0, c.z), point(c.f, out * way, 0, c.z + WALL), point(c.f, half * way, 0, c.z + WALL), SPOT, SPOT, SPOT, SPOT, c.f.tx * end_, c.f.ty * end_, 0) end
        end
      end
      local upper = walled and look.side ~= 'rail' and -0.45 or rim
      if z0 < a.z + upper or z1 < b.z + upper then
        quad(part(look.under), point(a.f, out * way, 0, min(a.z + upper, z0)), point(b.f, out * way, 0, min(b.z + upper, z1)), point(b.f, out * way, 0, b.z + upper), point(a.f, out * way, 0, a.z + upper),
          { a.s / 4, z0 / 4 }, { b.s / 4, z1 / 4 }, { b.s / 4, (b.z + upper) / 4 }, { a.s / 4, (a.z + upper) / 4 }, nx, ny, 0)
      end
    end
    if not solidHere then
      quad(part(look.under), point(a.f, out, 0, a.z - DEEP), point(a.f, -out, 0, a.z - DEEP), point(b.f, -out, 0, b.z - DEEP), point(b.f, out, 0, b.z - DEEP),
        { 0, v0 * 3 }, { out / 2, v0 * 3 }, { out / 2, v1 * 3 }, { 0, v1 * 3 }, 0, 0, -1)
      local before = place[i - 1]
      local g = min(a.l, a.r)
      local steel, TRUSS = look.pillar == 'tower', 1.9
      if steel and a.z - g > DEEP + TRUSS + 0.5 and b.z - min(b.l, b.r) > DEEP + TRUSS + 0.5 then -- a red lattice below it
        for _, way in ipairs({ 1, -1 }) do
          local off, up, down = (half - 0.5) * way, -DEEP - 0.05, -DEEP - TRUSS
          beam(part(RED), point(a.f, off, 0, a.z + down), point(b.f, off, 0, b.z + down), 0.26, 0.26, 3)
          local x, y = point(a.f, off, 0, a.z + (i % 2 == 0 and up or down)), point(b.f, off, 0, b.z + (i % 2 == 0 and down or up))
          beam(part(RED), x, y, 0.17, 0.17, 3)
          beam(part(RED), point(a.f, off, 0, a.z + up), point(a.f, off, 0, a.z + down), 0.15, 0.15, 3)
        end
        beam(part(RED), point(a.f, half - 0.5, 0, a.z - DEEP - TRUSS), point(a.f, 0.5 - half, 0, a.z - DEEP - TRUSS), 0.17, 0.17, 3)
      end
      if before and before.solid and a.solid or a.s >= nextPillar then
        if a.z - g > 2 and g > -900 then
          local top = a.z - DEEP + 0.1
          if steel then -- a tower of four legs with bars across
            local legs, head = {}, a.z - DEEP - (a.z - g > DEEP + TRUSS + 0.5 and TRUSS or 0)
            local w, d = half - 0.5, 1.5
            for k, c in ipairs({ { w, -d }, { -w, -d }, { -w, d }, { w, d } }) do
              legs[k] = c
              box(part(STONE), a.f, c[1], c[2], g - 1.5, max(low(p, a.f, c[1], a.z), g) + 0.35, 1, 1, 2)
              beam(part(STEEL), point(a.f, c[1], c[2], g), point(a.f, c[1], c[2], head), 0.3, 0.3, 3)
            end
            local levels = max(1, ceil((head - g) / 7))
            for e = 1, levels do
              local z0, z1 = g + (head - g) * (e - 1) / levels, g + (head - g) * e / levels
              for k = 1, 4 do
                local c, o = legs[k], legs[k % 4 + 1]
                beam(part(RED), point(a.f, c[1], c[2], z1), point(a.f, o[1], o[2], z1), 0.16, 0.16, 3)
                if (e + k) % 2 == 0 then c, o = o, c end
                beam(part(RED), point(a.f, c[1], c[2], z0), point(a.f, o[1], o[2], z1), 0.13, 0.13, 3)
              end
            end
          else -- two round columns below a beam
            box(part(look.under), a.f, 0, 0.8, a.z - DEEP - 0.9, top, out * 1.9, 1.7, 1)
            for _, way in ipairs({ 1, -1 }) do
              local q = half * 0.55 * way
              shapes.turned(part(look.under), { x = a.f.x + a.f.tx * 0.8, y = a.f.y + a.f.ty * 0.8, tx = a.f.tx, ty = a.f.ty, nx = a.f.nx, ny = a.f.ny }, q, 0, g - 1.5, { { 1.25, 0 }, { 1.25, 2.2 }, { 0.75, 2.6 }, { 0.75, a.z - DEEP - 1.9 - g + 1.5 }, { 1.15, a.z - DEEP - 0.8 - g + 1.5 } }, 14)
            end
          end
        end
        nextPillar = a.s + (steel and 24 or 28)
      end
    end
    emit()
  end
  for e, a in ipairs({ place[1], place[#place] }) do -- closed at both ends
    local way = e == 1 and -1 or 1
    local out = half + (walls <= #place and THICK or 0)
    local g = min(a.l, a.r)
    local bottom = a.solid and g - 0.6 or a.z - DEEP
    if a.z - bottom > 0.1 then
      quad(part(look.under), point(a.f, out, 0, bottom), point(a.f, -out, 0, bottom), point(a.f, -out, 0, a.z), point(a.f, out, 0, a.z), { 0, bottom / 4 }, { out / 2, bottom / 4 }, { out / 2, a.z / 4 },
        { 0, a.z / 4 }, a.f.tx * way, a.f.ty * way, 0)
    end
  end
  emit()
end

-- From the end of the road down to the ground, which is seldom level across the way. way: 1 at the far end, -1 at the start
local function apron(p, a, half, way, mat)
  local near, away = frame(p, a.s), frame(p, a.s + 5 * way)
  shapes.from({ near.x, near.y, a.z })
  local cut, road, wide = half > 12 and 14 or 6, part(mat), mat == p.track.road and 1 or half * 0.55
  local function edge(f, k)
    local off = half - 2 * half * k / cut
    return off, min(a.z, low(p, f, off, a.z + 3))
  end
  for k = 1, cut do
    local o0, g0 = edge(away, k - 1)
    local o1, g1 = edge(away, k)
    local u0, u1 = (k - 1) / cut * wide, k / cut * wide
    if g0 > a.z - 3 and g1 > a.z - 3 then
      quad(road, point(near, o0, 0, a.z), point(near, o1, 0, a.z), point(away, o1, 0, g1 - 0.05), point(away, o0, 0, g0 - 0.05), { u0, 0 }, { u1, 0 }, { u1, 0.42 * wide ^ 0.5 }, { u0, 0.42 * wide ^ 0.5 }, 0, 0, 1)
    end
  end
  emit(true)
end

-- Height of the road at `s`, or nil
local function roadAt(list, s)
  if s < list[1].s or s > list[#list].s then return nil end
  for i = 2, #list do
    local a, b = list[i - 1], list[i]
    if s <= b.s then return a.z + (b.z - a.z) * (s - a.s) / max(0.01, b.s - a.s) end
  end
end

-- Two posts and a beam over the road, `half` metres to both sides. Returns the frame and the height of the beam
local function gate(p, s, z, half, high)
  local f = frame(p, s)
  local steel = p.track.pillar == 'tower'
  for _, way in ipairs({ -1, 1 }) do
    local foot = min(z, low(p, f, half * way, z + 1)) - 0.8
    box(part(p.track.under), f, half * way, 0, foot, z + 0.5, 1.2, 1.2, 2)
    if steel then -- a mast of lattice
      local w = 0.32
      for _, c in ipairs({ { -w, -w }, { w, -w }, { w, w }, { -w, w } }) do beam(part(RED), point(f, half * way + c[1], c[2], z + 0.4), point(f, half * way + c[1], c[2], z + high + 0.4), 0.11, 0.11, 3) end
      for k = 0, 6 do
        local z0, z1 = z + 0.5 + (high - 0.1) * k / 7, z + 0.5 + (high - 0.1) * (k + 1) / 7
        local e = k % 2 == 0 and 1 or -1
        for _, side in ipairs({ -1, 1 }) do
          beam(part(RED), point(f, half * way - w * e, w * side, z0), point(f, half * way + w * e, w * side, z1), 0.06, 0.06, 3)
          beam(part(RED), point(f, half * way + w * side, -w * e, z0), point(f, half * way + w * side, w * e, z1), 0.06, 0.06, 3)
        end
      end
    else -- a round white one with red rings
      tube(part(WHITE), { point(f, half * way, 0, z + 0.4), point(f, half * way, 0, z + high) }, 0.24, 14, f.tx, f.ty)
      for _, k in ipairs({ 0.9, 1.7, 2.5 }) do tube(part(RED), { point(f, half * way, 0, z + k), point(f, half * way, 0, z + k + 0.4) }, 0.25, 14, f.tx, f.ty) end
    end
    box(part(LAMP), f, (half - 0.8) * way, -0.4, z + high - 0.25, z + high - 0.02, 0.9, 0.3, 3)
    shapes.flag(part(RACE), part(IRON), f, half * way, 0, z + high + 0.4, 2.6, 2, 1.5, 0.9)
  end
  if steel then
    for _, c in ipairs({ { -0.32, 0.05 }, { 0.32, 0.05 }, { -0.32, 0.75 }, { 0.32, 0.75 } }) do beam(part(RED), point(f, half + 0.3, c[1], z + high + c[2]), point(f, -half - 0.3, c[1], z + high + c[2]), 0.11, 0.11, 3) end
    local n = 14
    for k = 0, n - 1 do
      local q0, q1, e = half - 2 * half * k / n, half - 2 * half * (k + 1) / n, k % 2 == 0
      for _, side in ipairs({ -0.32, 0.32 }) do beam(part(RED), point(f, q0, side, z + high + (e and 0.05 or 0.75)), point(f, q1, side, z + high + (e and 0.75 or 0.05)), 0.06, 0.06, 3) end
    end
    return f, z + high + 0.8
  end
  box(part(WHITE), f, 0, 0, z + high, z + high + 0.4, 2 * half + 0.6, 0.5, 3)
  box(part(RED), f, 0, 0, z + high + 0.13, z + high + 0.27, 2 * half + 0.62, 0.52, 3)
  return f, z + high + 0.4
end

local function furnish(p)
  -- the start: a gate 14 m from the beginning
  local s = p.start + 14
  local z = roadAt(p.run, s)
  shapes.from({ p.x + p.tx * s, p.y + p.ty * s, z })
  local f, up = gate(p, s, z, HALF + 1.2, 5.6)
  box(part(IRON), f, 0, 0.05, up, up + 2.1, 6.3, 0.16, 3)
  sign(f, 0, -0.05, up + 0.05, 6, 2, 0, 2, 6, 2)
  -- the start line from edge to edge, and where a broken car is repaired: a green frame on the road round the car, and a cross in the middle of it
  shapes.soft(true) -- only to be seen, a wheel does not feel them
  shapes.from({ p.x, p.y, roadAt(p.run, 0) })
  local inner = p.track.kerb and HALF - KERB or HALF
  local function stripe(s0, s1, q0, q1, mat)
    local n = ceil((s1 - s0) / 0.5) -- the road bends every 4 m, so it goes in short pieces
    for k = 1, n do
      local a, b = s0 + (s1 - s0) * (k - 1) / n, s0 + (s1 - s0) * k / n
      local g0, g1, z0, z1 = frame(p, a), frame(p, b), roadAt(p.run, a) + 0.025, roadAt(p.run, b) + 0.025
      quad(part(mat or PIT), point(g0, q1, 0, z0), point(g0, q0, 0, z0), point(g1, q0, 0, z1), point(g1, q1, 0, z1), mesh.SPOT, mesh.SPOT, mesh.SPOT, mesh.SPOT, 0, 0, 1)
    end
  end
  stripe(4.4, 4.9, 0.15 - inner, inner - 0.15, WHITE)
  for _, way in ipairs({ -1, 1 }) do
    stripe(-5.8, 3.8, 3.6 * way - 0.09, 3.6 * way + 0.09)
    stripe(-1 + 4.8 * way - 0.09, -1 + 4.8 * way + 0.09, -3.6, 3.6)
  end
  stripe(-2.2, -1.4, -0.4, 0.4)
  stripe(-1.4, -0.6, -1.2, 1.2)
  stripe(-0.6, 0.2, -0.4, 0.4)
  -- arrows on the ramp: they show the way up
  for k = 0, 2 do
    local s0 = p.lip - 4.5 - k * 4.5
    if s0 > p.foot then
      shapes.from({ p.x + p.tx * s0, p.y + p.ty * s0, roadAt(p.run, s0) })
      for _, way in ipairs({ -1, 1 }) do
        for e = 0, 5 do
          local q0, q1 = 3.6 * (1 - e / 6), 3.6 * (1 - (e + 1) / 6)
          local a0, a1 = s0 - 2.4 * q0 / 3.6, s0 - 2.4 * q1 / 3.6
          local function on(s_, q) return point(frame(p, s_), q * way, 0, roadAt(p.run, s_) + 0.03) end
          quad(part(p.track.arrow), on(a0, q0), on(a0 + 0.85, q0), on(a1 + 0.85, q1), on(a1, q1), mesh.SPOT, mesh.SPOT, mesh.SPOT, mesh.SPOT, 0, 0, 1)
        end
      end
    end
  end
  shapes.soft(false)
  -- the barrier in front of it: two arms that lie across the road until the car is whole. They are only to be seen, see settle()
  for _, way in ipairs({ -1, 1 }) do
    local g, q = frame(p, 5.4), (HALF + 0.75) * way
    local h = roadAt(p.run, 5.4)
    shapes.from({ g.x, g.y, h })
    box(part(IRON), g, q, 0, min(h, low(p, g, q, h + 1)) - 0.6, h + 1.25, 0.46, 0.5, 2)
    box(part(GROUND.hazard), g, q, 0, h + 0.4, h + 0.9, 0.5, 0.54, 3)
    local c = point(g, q, 0, h + 1.02)
    local function on(off, back, up) return { c[1] - g.nx * off * way - g.tx * back, c[2] - g.ny * off * way - g.ty * back, c[3] + (up or 0) } end
    alive.arm({ c = c, axis = { g.tx, g.ty, 0 }, way = -way, make = function()
      local pieces = 8
      for k = 0, pieces - 1 do beam(part(k % 2 == 0 and RED or WHITE), on((HALF + 0.7) * k / pieces, 0.32), on((HALF + 0.7) * (k + 1) / pieces, 0.32), 0.1, 0.2, 3) end
      beam(part(IRON), on(-0.95, 0.32), on(0.1, 0.32), 0.16, 0.26, 3)
      beam(part(IRON), on(-1.2, 0.32), on(-0.7, 0.32), 0.36, 0.52, 3)
      tube(part(IRON), { on(0, 0.2), on(0, 0.42) }, 0.14, 10, g.nx, g.ny)
      local m = HALF * 0.55 -- the round sign: no entry
      for k = 0, 19 do
        local a, b = 2 * pi * k / 20, 2 * pi * (k + 1) / 20
        local function rim(back, a_) return on(m + 0.46 * math.cos(a_), back, 0.46 * math.sin(a_)) end
        for _, side in ipairs({ -1, 1 }) do
          local back = 0.32 + 0.12 * side
          if k % 2 == 0 then quad(part(RED), on(m, back), rim(back, a), rim(back, b), rim(back, 2 * b - a), mesh.SPOT, mesh.SPOT, mesh.SPOT, mesh.SPOT, -g.tx * side, -g.ty * side, 0) end
        end
        local mid = (a + b) / 2
        quad(part(RED), rim(0.2, a), rim(0.2, b), rim(0.44, b), rim(0.44, a), mesh.SPOT, mesh.SPOT, mesh.SPOT, mesh.SPOT, -g.nx * way * math.cos(mid), -g.ny * way * math.cos(mid), math.sin(mid))
      end
      for _, back in ipairs({ 0.185, 0.455 }) do beam(part(WHITE), on(m - 0.31, back), on(m + 0.31, back), 0.03, 0.16, 3) end
    end })
  end
  -- along the way: slim masts with lamps, or arches of lattice over the steel
  local steel = p.track.pillar == 'tower'
  local many = max(1, floor((p.foot - p.start - 30) / (steel and 60 or 30)))
  for k = 1, many - 1 do
    local at = p.start + 20 + (p.foot - p.start - 30) * k / many
    local h, g = roadAt(p.run, at), frame(p, at)
    if h and steel then
      shapes.from({ g.x, g.y, h })
      local function bow(r, n, a_) return point(g, (HALF + 0.75 + r) * math.cos(pi * a_ / n), 0, h - 0.4 + (6.6 + r) * max(0, math.sin(pi * a_ / n)) ^ 0.7) end
      local n = 16
      for e = 0, n - 1 do
        beam(part(RED), bow(0, n, e), bow(0, n, e + 1), 0.14, 0.14, 3)
        beam(part(RED), bow(0.7, n, e), bow(0.7, n, e + 1), 0.14, 0.14, 3)
        beam(part(RED), bow(e % 2 == 0 and 0 or 0.7, n, e), bow(e % 2 == 0 and 0.7 or 0, n, e + 1), 0.08, 0.08, 3)
      end
      for e = -1, 1 do box(part(LAMP), g, e * 2.6, 0, h + 5.7 - 0.35 * abs(e), h + 5.8 - 0.35 * abs(e), 0.8, 0.3, 3) end
    elseif h then
      local way = k % 2 == 0 and 1 or -1
      local q = (HALF + 0.9) * way
      local foot = low(p, g, q, h + 1)
      if h - foot > 6 then foot = h - 1.2 end
      tube(part(STEEL), { point(g, q, 0, foot - 0.5), point(g, q, 0, h + 7), point(g, q - 0.5 * way, 0, h + 7.6), point(g, q - 2 * way, 0, h + 7.7) }, { 0.13, 0.09, 0.08, 0.07 }, 8, g.tx, g.ty)
      box(part(LAMP), g, q - 2 * way, 0, h + 7.55, h + 7.65, 1.1, 0.36, 3)
    end
    emit()
  end
  -- the gate before the ramp, with the speed on it
  s = p.foot - 2
  z = roadAt(p.run, max(p.run[1].s, s))
  shapes.from({ p.x + p.tx * s, p.y + p.ty * s, z })
  f, up = gate(p, s, z, HALF + 1.2, 6.4)
  box(part(IRON), f, 0, 0.05, up, up + 2.1, 6.3, 0.16, 3)
  sign(f, 0, -0.05, up + 0.05, 6, 2, 6, 2, 6, 2)
  box(part(IRON), f, 0, 0.05, up - 2.05, up - 0.4, 0.75 * (#tostring(p.speed) + 5) + 0.2, 0.12, 3)
  number(f, 0, -0.02, up - 1.98, 1.5, p.speed, unpack(KMH))
  -- lamps along the edge of the ramp
  local lamps = ceil((p.lip - p.foot) / 5)
  for k = 0, lamps do
    local at = p.foot + (p.lip - p.foot - 0.3) * k / lamps
    local h, g = roadAt(p.run, at), frame(p, at)
    for _, way in ipairs({ -1, 1 }) do box(part(LAMP), g, (HALF + p.track.thick / 2) * way, 0, h + p.track.high, h + p.track.high + 0.14, 0.24, 0.24, 2) end
  end
  f = frame(p, p.lip - 0.4)
  for _, way in ipairs({ -1, 1 }) do shapes.flag(part(RACE), part(IRON), f, (HALF + p.track.thick / 2) * way, 0, p.top + p.track.high, 3.4, 2, 1.9, 1.15) end
  emit(true)
  -- the landing: chequers where it begins, and how far one has jumped every 10 m
  shapes.from({ p.x + p.tx * p.first, p.y + p.ty * p.first, p.top })
  local function chequers(d0, d1, half) -- lies on the ground, so it is cut up as that is
    local across = 12
    for k = 1, across do
      local q0, q1 = half - 2 * half * (k - 1) / across, half - 2 * half * k / across
      local a, b = frame(p, p.first + d0), frame(p, p.first + d1)
      local function on(g, q, d) return point(g, q, 0, p.surface(d, q) + 0.04) end
      quad(part(RACE), on(a, q0, d0), on(a, q1, d0), on(b, q1, d1), on(b, q0, d1), { (half - q0) / 9.6, 0.127 }, { (half - q1) / 9.6, 0.127 }, { (half - q1) / 9.6, 0.248 }, { (half - q0) / 9.6, 0.248 }, 0, 0, 1)
    end
  end
  chequers(0, 1.2, 9.4)
  chequers(1.2, 2.4, 9.4)
  local function boards(m) -- behind the barriers
    local d = m - p.gap
    for _, way in ipairs({ -1, 1 }) do
      local digits = #tostring(m)
      local mid = (course.half(d) - 0.7) * way
      local g, h = frame(p, p.lip + m), p.surface(d, mid)
      box(part(IRON), g, mid, 0.05, h - 0.5, h + 1.2, 0.1, 0.1, 0)
      box(part(IRON), g, mid, 0.05, h + 1.2, h + 2.46, 0.6 * (digits + 1) + 0.06, 0.08, 3)
      number(g, mid, -0.02, h + 1.23, 1.2, m, unpack(METRES))
      number(frame(p, p.lip + m, 0), -mid, -0.12, h + 1.23, 1.2, m, unpack(METRES)) -- also from the other side
    end
    emit()
  end
  for m = ceil((p.gap + 3) / 10) * 10, min(p.stop - p.lip - 12, p.gap + 100), 10 do boards(m) end
  for m = ceil((p.gap + 100) / 50) * 50 + 50, p.stop - p.lip - 12, 50 do boards(m) end
  local function flags(d, tall)
    for _, way in ipairs({ -1, 1 }) do
      local q = (course.half(d) - 0.7) * way
      shapes.flag(part(RACE), part(IRON), frame(p, p.first + d), q, 0, p.surface(d, q) - 0.3, tall, 2, 1.9, 1.15)
    end
  end
  flags(0.4, 3.8)
  shapes.from({ p.x + p.tx * p.stop, p.y + p.ty * p.stop, p.surface(p.long, 0) })
  if p.ends then -- the bottom
    chequers(p.long - 3.6, p.long - 2.4, course.WIDE - 3)
    chequers(p.long - 2.4, p.long - 1.2, course.WIDE - 3)
    flags(p.long - 3, 5)
  else -- a barrier of tyres where the way ends in the air
    local g, wide = frame(p, p.stop - 1.5), course.WIDE
    local h = p.surface(p.long - 1.5, 0)
    for q = -wide + 0.7, wide - 0.6, 1.15 do
      for k = 0, 2 do
        shapes.turned(part(k % 2 == 0 and RUBBER or WHITE), g, q, 0, h + 0.02 + k * 0.38, { { 0.4, 0 }, { 0.55, 0.06 }, { 0.55, 0.3 }, { 0.4, 0.36 }, { 0.1, 0.37 } }, 10)
      end
      emit()
    end
    box(part(RED), g, 0, 0.9, h - 0.5, h + 1.6, 2 * wide, 0.4, 2)
  end
  emit(true)
end

-- Height of the middle of a car above the end of the ramp, `x` metres behind it, at the speed of the sign
local function flight(p, x) return x * TAN - GRAVITY * x * x * (1 + TAN * TAN) / (2 * p.fast * p.fast) + 0.6 end

-- The ring of fire, on the roof of the train in the middle
local function ring(p)
  local i = ceil(p.count / 2)
  local x = BEFORE + (i - 0.5) * trains.PITCH[p.what]
  local f = frame(p, p.lip + x)
  local z, r = p.top + flight(p, x) + 0.4, 5.6
  shapes.from({ f.x, f.y, z })
  local sides, hot = 28, part(LAVA)
  local function around(k, off, wide)
    local a = 2 * pi * k / sides
    local c, s = math.cos(a), math.sin(a)
    return point(f, c * (r + off), wide, z + s * (r + off)), c, s
  end
  for k = 0, sides - 1 do
    for e = 0, 5 do
      local a0, a1 = 2 * pi * e / 6, 2 * pi * (e + 1) / 6
      local t = 0.5
      local p1, c, s = around(k, t * math.cos(a0), t * math.sin(a0))
      local p2 = around(k + 1, t * math.cos(a0), t * math.sin(a0))
      local p3 = around(k + 1, t * math.cos(a1), t * math.sin(a1))
      local p4 = around(k, t * math.cos(a1), t * math.sin(a1))
      local out, side = math.cos((a0 + a1) / 2), math.sin((a0 + a1) / 2)
      local u, v = k / sides * 2, e / 6 * 0.25
      quad(hot, p1, p2, p3, p4, { u, v }, { u + 2 / sides, v }, { u + 2 / sides, v + 0.25 / 6 }, { u, v + 0.25 / 6 }, f.nx * c * out + f.tx * side, f.ny * c * out + f.ty * side, s * out)
    end
  end
  local roof = p.rails + trains.HIGH[p.what] - 0.5
  for _, way in ipairs({ -1, 1 }) do beam(part(IRON), point(f, 3.2 * way, 0, roof), point(f, 3.9 * way, 0, z - 3.9), 0.35, 0.35, 3) end
  emit(true)
end

local function build(p, fire)
  local walls = 1 -- it has walls from a little behind the start: up to there a car can come in from the side
  while p.run[walls].s < 10 do walls = walls + 1 end
  for i, a in ipairs(p.run) do
    if i >= walls then break end
    local f = frame(p, a.s)
    if a.z - min(low(p, f, HALF, a.z + 1), low(p, f, -HALF, a.z + 1)) > 4 then
      walls = i
      break
    end
  end
  shapes.group('track')
  road(p, p.run, HALF, walls, p.track.solid)
  apron(p, p.run[1], HALF, -1, p.track.road)
  shapes.group('course')
  course.build(shapes, p, frame, ground, GROUND, alive)
  if p.ends then apron(p, { s = p.stop, z = p.surface(p.long, 0) }, course.half(p.long), 1, GROUND.road) end
  shapes.group('track')
  furnish(p)
  shapes.group('trains')
  local first = p.lip + BEFORE
  for i = 1, p.count do
    local f = frame(p, first + (i - 0.5) * trains.PITCH[p.what], i % 2 == 0 and 1 or -1)
    shapes.from({ f.x, f.y, p.rails })
    trains.build(shapes, p.what, i, f, p.rails, function(x, y) return max(ground(x, y, p.rails - 1.5), p.rails - 250) end)
  end
  emit(true)
  shapes.group('lava')
  p.lavaAt = burnt.build(shapes, p, p.lip + 1, p.stop + (p.ends and 20 or 30), ground, sea, frame, GROUND, alive)
  if fire then ring(p) end
  shapes.group('cannons')
  alive.finish()
end

-- the car -------------------------------------------------------------------------------------

-- Where a point is: metres ahead of the place of the car when the jump was made, and to the left
local function where(p, pos)
  local dx, dy = pos.x - p.x, pos.y - p.y
  return dx * p.tx + dy * p.ty, dy * p.tx - dx * p.ty
end

-- Height of the way down there, or nil
local function groundAt(p, s, q)
  local d = s - p.first
  if d >= 0 and d <= p.long and abs(q) < course.half(d) + 0.3 then return p.surface(d, q) end
end

local SLOW = { 0.5, 0.25, 0.125 }
local state, rest, slowed, over_ = 'idle', 0.6, nil, 0 -- rest: height of the car above the road while it rolls. slowed: { before, now, left }, left in seconds
local asked = 0 -- seconds until the car is asked again how it is
local arms, stood = 0, 0 -- the barrier at the start: 0 closed, 1 open. How long the car is there
local HOLD, HEALS = 1.2, 3 -- seconds the arms stay away after the physics were read, and how often they are read anew for them
local hold, heals, looked = 0, 0, false -- looked: since it is open, whether the way is really free
local best = 0

local function slow(factor, seconds)
  if not simTimeAuthority then return end
  if factor and not slowed then
    slowed = { before = simTimeAuthority.get(), now = factor, left = seconds }
    simTimeAuthority.setInstant(factor)
  elseif not factor and slowed then
    -- when the player has set another speed himself, it stays
    if simTimeAuthority.getPause() or abs((simTimeAuthority.get() or 0) - slowed.now) < 0.01 then simTimeAuthority.set(slowed.before or 1) end
    slowed = nil
  end
end

local function finish(p, s, landed)
  state, over_ = 'over', 0.5
  local metres = floor(max(0, s - p.lip) + 0.5)
  local record = landed and metres > best
  if landed then best = max(best, metres) end
  if p.info then p.info.best = best > 0 and best or nil end
  M.info, M.changed = p.info, true
  guihooks.trigger('EndlessRoadsJump', { metres = metres, landed = landed, record = record, speed = p.took })
end

-- The physics take the arms of the barrier too, where they are when they are read, and a car would run into them there although the
-- barrier is open. So they are far away in that moment, and come back a little later
local function swing() alive.raise(1.5 * arms * arms * (3 - 2 * arms), hold > 0) end
util.before = function()
  hold = HOLD
  swing()
end

-- Is there something solid where the arms lie when it is closed?
local function walled(p)
  local g = frame(p, 5.4 - 0.32)
  local h = roadAt(p.run, 5.4 - 0.32)
  for _, q in ipairs({ -0.75, -0.3, 0.3, 0.75 }) do
    if castRayStatic(vec3(g.x + g.nx * q * HALF, g.y + g.ny * q * HALF, h + 2.2), vec3(0, 0, -1), 5) < 1.5 then return true end
  end
  return false
end

-- Every frame, also while the game is paused: brings them back, and looks whether the way is free. Another mod can have had the physics
-- read while it was closed
local function settle(p, dt)
  if forest.othersWork() then
    if hold <= 0 then util.before() end
    hold = HOLD
    return
  end
  if hold > 0 then
    hold = hold - min(dt, 0.1) -- the reading takes one long frame
    if hold > 0 then return end
    looked = false
  elseif arms < 1 then
    looked = false
    return
  end
  if not looked then
    looked = true
    if heals < HEALS and walled(p) then
      heals = heals + 1
      return util.reload()
    end
    swing()
  end
end

-- The barrier in front of the start. It opens when the car is repaired, or when it has stood there for a moment and nothing is broken, and closes behind it
local function gateway(dt, car, here, s, mends)
  if here and s < 4 then
    if not repair.busy then stood = stood + dt end
  elseif not here or s > 9 then stood = max(0, min(stood, 1.5) - dt) end
  local free
  if repair.busy then free = repair.done
  else free = stood > 0.8 or not mends or here and (arms > 0.5 or car:getVelocity():length() > 9) end
  local to = max(0, min(1, arms + (free and dt / 0.55 or -dt / 1.1)))
  if to == arms then return end
  arms = to
  swing()
end

-- Every frame: follows the car over the jump. dt: seconds of the game, for what moves. level: the slow motion, 0 none, else a number in SLOW. seconds: how long it lasts,
-- on the clock of the player. mends: whether a broken car at the START is repaired
function M.watch(dtReal, dt, level, seconds, mends)
  local p = site
  if not p or M.busy then return end
  settle(p, dtReal)
  if simTimeAuthority and simTimeAuthority.getPause() or core_replay and core_replay.state.state == 'playback' then return end
  if slowed then
    slowed.left = slowed.left - dtReal
    if slowed.left <= 0 then slow(nil) end
  end
  if over_ > 0 then
    over_ = over_ - dtReal
    if over_ <= 0 then slow(nil) end
  end
  local car = be:getPlayerVehicle(0)
  if not car then return end
  course.finish(p, car)
  local pos = car:getPosition()
  local s, q = where(p, pos)
  local z = roadAt(p.run, s)
  asked = asked - dtReal
  local here = z and s < 10 and abs(q) < HALF + 1 and pos.z - z > -1.5 and pos.z - z < 4 -- where it is repaired
  if mends and here then
    if asked <= 0 and not repair.busy then
      asked = 0.1 -- so often that the repair begins at once
      car:queueLuaCommand(repair.ASK)
    end
  else
    asked = min(asked, 0)
  end
  repair.update(dtReal, car, z)
  gateway(dtReal, car, here, s, mends)
  alive.update(dt, core_camera and core_camera.getPosition() or pos, car)
  if state ~= 'air' then
    if z and abs(q) < HALF + 1 and pos.z - z > -0.5 and pos.z - z < 3 then
      if s < p.lip - 3 then
        rest = state == 'run' and rest + (pos.z - z - rest) * min(1, dtReal * 4) or pos.z - z
        state = 'run'
      end
    elseif state == 'run' and s > p.lip and abs(q) < HALF + 2 and s < p.lip + 12 then
      local v = car:getVelocity()
      local ahead = v.x * p.tx + v.y * p.ty
      if ahead > 6 then
        state, p.took, p.air = 'air', floor(sqrt(v.x * v.x + v.y * v.y + v.z * v.z) * 3.6 + 0.5), 0
        if SLOW[level] then slow(SLOW[level], seconds) end
        guihooks.trigger('EndlessRoadsJump', { flying = true, speed = p.took })
      else
        state = 'idle'
      end
    elseif state == 'run' or s < p.lip then
      state = 'idle'
    end
  else
    p.air = p.air + dtReal
    local floorZ = groundAt(p, s, q)
    if floorZ and pos.z > floorZ - 0.5 then
      if pos.z - floorZ < rest + 0.25 then finish(p, s, true) end
    elseif s < p.lip - 2 then -- taken back
      state, over_ = 'idle', 0.01
    elseif pos.z < p.top - DROP - CLEAR + rest or p.air > 60 then
      finish(p, s, false)
    end
  end
  -- the lava
  local over = groundAt(p, s, q)
  local onRoad = over and pos.z > over - 0.5 -- the way down can lie just above it
  local hot = p.lavaAt and not onRoad and p.lavaAt(s, q)
  if hot and pos.z < hot + 1.3 and p.burnt ~= car:getId() then
    p.burnt = car:getId()
    car:queueLuaCommand('if not endlessRoads_lava then extensions.load("endlessRoads_lava") endlessRoads_lava.water = false end endlessRoads_lava.burn()')
  elseif not hot then
    p.burnt = nil
  end
end

-- The car says that it is broken. It has only been asked at the START
function M.repair(car)
  if not site or M.busy or repair.busy then return end
  asked, stood = 3, 0
  repair.start(car)
end

-- For meter.lua: the names of its meshes in one of the groups of build()
function M.meshes(group) return shapes.of(group) end

-- A cannon ball has hit the car, and the push it gave away
function M.struck(...) alive.struck(...) end

-- After a reset: the car is whole again, wherever it is
function M.onVehicleReset(car)
  repair.onReset(car)
  if site then site.burnt = nil end
  if state == 'air' then state = 'idle' end
  slow(nil)
  over_ = 0
end

-- The car is about to be put somewhere else: no repair, no slow motion
function M.calm()
  repair.stop()
  slow(nil)
  state, over_ = 'idle', 0
end

-- Puts the car on the start line: where it stood when the button was pressed
function M.toStart()
  local p, car = site, be:getPlayerVehicle(0)
  if not p or M.busy or not car then return false end
  M.calm()
  p.burnt = nil
  spawn.safeTeleport(car, vec3(p.x, p.y, roadAt(p.run, 0) + 0.4), quatFromDir(vec3(p.tx, p.ty, 0), vec3(0, 0, 1)), nil, nil, false)
  return true
end

-- from outside --------------------------------------------------------------------------------

local function clear()
  site, state, over_, arms, stood, hold, heals, looked = nil, 'idle', 0, 0, 0, 0, 0, false
  slow(nil)
  repair.stop()
  alive.clear()
  local back = clearing.back('jump')
  return shapes.clear() or back
end

-- Is this point on the jump that stands, or in it?
local function covers(pos)
  local s, q = where(site, pos)
  return s > site.start - 3 and s < site.stop + 3 and abs(q) < (s < site.first and HALF + 1 or course.half(s - site.first) + 2)
end

-- Is this point on what belongs to the jump, the burnt land included, with some room around it?
function M.covers(x, y)
  if not site then return false end
  local s, q = where(site, { x = x, y = y })
  return s > site.start - 6 and s < site.stop + 8 and abs(q) < (s < site.lip and HALF + 4 or burnt.SIDE + 3)
end

-- Would a car there fall when the jump goes away? Next to the ground, as on the START, another one can be built at once
function M.isOn(pos)
  if not site or not covers(pos) then return false end
  if abs(where(site, pos)) < 10 then return false end
  return not terrain or pos.z - (terrain:getHeight(vec3(pos.x, pos.y, 0)) or -1000) > 2.2
end

-- at: { x, y, z, tx, ty }, a place and the way ahead. what: 1 trains, 2 lorries. fire: with the ring. track: a number in TRACKS. The work is left to update()
function M.start(at, what, count, fire, track)
  clear()
  course.reset()
  M.info, M.problem, M.busy, M.waiting = nil, nil, true, false
  job = coroutine.create(function()
    for name, file in pairs(FILES) do
      if not scenetree.findObject(name) then loadJsonMaterialsFile(file) end
      if not scenetree.findObject(name) then error('the game did not load ' .. file) end
    end
    terrain, sea = core_terrain.getTerrain(), nil
    for _, plane in ipairs(util.objectsOf('WaterPlane')) do sea = max(sea or -1000, plane:getPosition().z) end
    local away = { x = at[1], y = at[2], tx = at[4], ty = at[5] }
    local function free(test)
      forest.keepFree('jump', function(x, y) return test(where(away, { x = x, y = y })) end)
      M.waiting = true
      while forest.working() do coroutine.yield() end
      M.waiting = false
      for _ = 1, 10 do coroutine.yield() end -- what has just gone may still be in the way of the rays
    end
    free(function(s, q) return s > -BACK - 8 and s < RUN + 130 + MOST and abs(q) < course.WIDE + 3 end)
    -- What the map has on the ground beyond the ramp goes, then all is measured again: the way can lie lower now
    local kept = placed.ids()
    local function open(from, to)
      local n = clearing.take('jump', function(x, y, corner)
        local s, q = where(away, { x = x, y = y })
        return s > from and (corner or s < to and abs(q) < burnt.SIDE + 4)
      end, terrain, kept, pace)
      if n == 0 then return false end
      util.reload()
      for _ = 1, 3 do coroutine.yield() end
      return true
    end
    local p, problem = plan(at, what, count, track)
    if open(p and p.lip + 1 or 70, (p and p.stop or 70 + MOST) + 20) or not p then
      p, problem = plan(at, what, count, track)
      if p and open(p.lip + 1, p.stop + 20) then p, problem = plan(at, what, count, track) end
    end
    if not p then
      M.problem = problem
      return
    end
    free(function(s, q) return s > p.start - 8 and s < p.stop + 8 and abs(q) < HALF + 4 or s > p.lip and s < p.stop + 20 and abs(q) < burnt.SIDE + 2 end)
    build(p, fire)
    util.reload() -- the wheels run on the new road
    p.info = { gap = floor(p.gap + 0.5), speed = p.speed, high = floor(p.deep + 0.5), run = floor(p.lip + 0.5), long = floor(p.long + 0.5), down = floor(p.down + 0.5), cliff = p.edge ~= nil, bottom = p.ends }
    site, M.info, best = p, p.info, 0
    log('I', 'endlessRoads', string.format('jump: %d x %s, gap %.1f m, %d km/h, run-up %.0f m, ramp %.1f m high, %.0f m above the ground, then %.0f m of hard ground, %.0f m down%s, %d things of the map out of the way, %d meshes, %d cannons, %d smokes', count,
      what == 2 and 'lorry' or 'train', p.gap, p.speed, p.foot - p.start, p.top - p.footZ, p.deep, p.long, p.down, p.ends and '' or ', not to the bottom', clearing.count, shapes.count(), alive.counts()))
    local car = be:getPlayerVehicle(0)
    if car and covers(car:getPosition()) then -- the road has come up under it
      M.busy = false
      M.toStart()
    end
  end)
end

-- One frame of work. Returns an error, or nil
function M.update()
  if not job then return end
  sliceEnd = clock() + SLICE
  local ok, err = coroutine.resume(job)
  if ok and coroutine.status(job) ~= 'dead' then return end
  job, M.busy, M.waiting, M.changed = nil, false, false, true
  if not ok then M.problem = 'The jump could not be built, see the error above.' end
  if not site then
    if clear() then util.reload() end
    forest.release('jump')
  end
  return not ok and tostring(err) or nil
end

function M.stop(leaving)
  job, M.busy, M.waiting, M.info, M.problem = nil, false, false, nil, nil
  if clear() and not leaving then util.reload() end -- what was solid stays solid until then
  if not leaving then forest.release('jump') end -- when the level goes, forest.leave() does it
end

function M.onLevelEnd()
  M.stop(true)
  clearing.forget()
  terrain, sea = nil, nil
end

return M
