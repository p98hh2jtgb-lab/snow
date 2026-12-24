-- Endless Roads: the closed road behind the car, for the start of a video on a bridge.
--
-- Where the car stands when the player presses the button there are white start lines on the asphalt in front of it, and nothing else.
-- Behind it the road is closed: a low row of concrete with lamps and cones, that hides nothing. Then there is free road, and behind that
-- the reason: a meteor has hit the road. It lies in a crater of lava, the asphalt round it stands on edge, pieces of it lie about, and
-- smoke rises. All of it stands still, without a flame and without a lamp of its own, so it costs no more than a house.
-- The road is measured with rays, so the scene follows a bend and is as wide as the road. What has no room is left out.

local mesh = require('ge/extensions/endlessRoads/mesh')
local util = require('ge/extensions/endlessRoads/util')
local lively = require('ge/extensions/endlessRoads/alive')
local abs, ceil, cos, floor, max, min, pi, sin, sqrt = math.abs, math.ceil, math.cos, math.floor, math.max, math.min, math.pi, math.sin, math.sqrt

local M = {
  busy = false,
  info = nil,      -- { long, meteor } of the scene that stands
  problem = nil,   -- why there is none, for the panel
  changed = false, -- something new for the panel
}
M.NONE = 'Stop the car on the road first. The barriers come right behind it.'

local NAME, JUMP, BRIDGE = 'endlessRoads_closed_', 'endlessRoads_jump_', 'endlessRoads_bridge_'
local FILES = { [JUMP .. 'lava'] = '/art/endlessRoads/jump/main.materials.json', [BRIDGE .. 'paper'] = '/art/endlessRoads/bridge/main.materials.json' }
local CRUST, LAVA, CONCRETE, CLOSED, LAMP = JUMP .. 'crust', JUMP .. 'lava', JUMP .. 'concrete', JUMP .. 'closed', BRIDGE .. 'beacon'
local WHITE, RED, IRON = BRIDGE .. 'white', BRIDGE .. 'red', BRIDGE .. 'iron'

local SLICE = 0.004      -- seconds of work per frame
local STEP = 2           -- metres between two measured places of the road
local LONG = 56          -- metres of road that are measured behind the car
local FAR = 14           -- metres to each side in which an edge is looked for
local SIDE = 7           -- metres to each side where the road has none
local EDGE = 0.2         -- metres of height that end the road
local FREE = 24          -- metres from the barriers to the middle of the meteor, less where the road ends before
local SPOT = mesh.SPOT

local shapes = mesh.new(NAME, { [CRUST] = 6, [CONCRETE] = 4 })
local alive = lively.new(shapes, NAME)
local part, quad, point, box, emit = shapes.part, shapes.quad, shapes.point, shapes.box, shapes.emit

local clock = os.clockhp or os.clock
local job, sliceEnd = nil, 0
local stands = false
local place               -- at, see start()

local function pace()
  if job and coroutine.running() == job and clock() > sliceEnd then coroutine.yield() end
end
shapes.pace = pace

-- measuring -----------------------------------------------------------------------------------

local from, DOWN = vec3(0, 0, 0), vec3(0, 0, -1)

-- Height of the road at x, y, looked at from a little above `z`, or nil
local function height(x, y, z)
  from:set(x, y, z + 1.6)
  local d = castRayStatic(from, DOWN, 6)
  return d < 5.99 and z + 1.6 - d or nil
end

local function frameOf(x, y, tx, ty) return { x = x, y = y, tx = tx, ty = ty, nx = -ty, ny = tx } end

-- Metres of road to the left (way 1) or the right of a frame, and whether it ends there
local function width(f, z, way)
  local q, h = 0, z
  while q < FAR do
    local at = height(f.x + f.nx * way * (q + 0.25), f.y + f.ny * way * (q + 0.25), h)
    if not at or abs(at - h) > EDGE then
      pace()
      return q, true
    end
    q, h = q + 0.25, at
  end
  pace()
  return SIDE, false
end

-- The road the map knows at x, y: its middle and half its width, or nil. For a road as high as the grass beside it, which no ray tells apart
local function known(x, y, z)
  local ok, cx, cy, r = pcall(function()
    local one, two = map.findClosestRoad(vec3(x, y, z))
    if not one then return end
    local nodes = map.getMap().nodes
    local a, b = nodes[one], nodes[two]
    local dx, dy = b.pos.x - a.pos.x, b.pos.y - a.pos.y
    local t = max(0, min(1, ((x - a.pos.x) * dx + (y - a.pos.y) * dy) / max(0.01, dx * dx + dy * dy)))
    return a.pos.x + dx * t, a.pos.y + dy * t, a.radius + (b.radius - a.radius) * t
  end)
  if ok and cx and r > 1.5 and (cx - x) ^ 2 + (cy - y) ^ 2 < r * r then return cx, cy, r end
end

-- Metres of road to the left and the right of a frame, and whether both are real edges
local function sides(f, z)
  local l, left = width(f, z, 1)
  local r, right = width(f, z, -1)
  if not (left and right) then
    local cx, cy, half = known(f.x, f.y, z)
    if cx then
      local q = (cx - f.x) * f.nx + (cy - f.y) * f.ny
      if not left then l = max(0.5, min(l, q + half)) end
      if not right then r = max(0.5, min(r, half - q)) end
    end
  end
  return l, r, left and right
end

-- The way of the road where the car stands. A car that does not stand quite straight has a straight scene all the same
local function straight(x, y, z, tx, ty)
  local ax, ay = tx, ty
  for _ = 1, 3 do
    local mids = {}
    for i, d in ipairs({ -1.5, 1.5 }) do
      local f = frameOf(x + ax * d, y + ay * d, ax, ay)
      local h = height(f.x, f.y, z)
      if not h then return tx, ty end
      local l, r, sure = sides(f, h)
      if not sure then return ax, ay end
      mids[i] = { f.x + f.nx * (l - r) / 2, f.y + f.ny * (l - r) / 2 }
    end
    local dx, dy = mids[2][1] - mids[1][1], mids[2][2] - mids[1][2]
    local n = sqrt(dx * dx + dy * dy)
    if n < 1 or (dx * tx + dy * ty) / n < 0.8 then return tx, ty end -- across the road: as the car stands
    ax, ay = dx / n, dy / n
  end
  return ax, ay
end

-- The road from the car backwards: a list of { f, z, l, r }, f looks away from the car
local function trace(x, y, z, tx, ty)
  local list, first, mx, my = {}, nil, nil, nil
  for i = 0, ceil(LONG / STEP) do
    if i > 0 then x, y = x + tx * STEP, y + ty * STEP end
    local h = height(x, y, z)
    if not h or i > 0 and abs(h - z) > 0.8 then break end
    z = h
    local f = frameOf(x, y, tx, ty)
    local l, r, sure = sides(f, z)
    if l + r < 2.4 then break end
    list[#list + 1] = { f = f, z = z, l = l, r = r }
    if sure then -- it follows a bend: the way from one middle to the next, and never away from the middle
      local off = (l - r) / 2
      first = first or off
      local cx, cy = x + f.nx * off, y + f.ny * off
      if mx then
        local dx, dy = cx - mx, cy - my
        local n = sqrt(dx * dx + dy * dy)
        if n > 0.5 and (dx * tx + dy * ty) / n > 0.9 then
          local k = max(-0.12, min(0.12, (off - first) * 0.15))
          tx, ty = dx / n + f.nx * k, dy / n + f.ny * k
          n = sqrt(tx * tx + ty * ty)
          tx, ty = tx / n, ty / n
        end
      end
      mx, my = cx, cy
    else mx = nil end
  end
  return list
end

-- building ------------------------------------------------------------------------------------

local function build(at, half)
  local z = height(at[1], at[2], at[3])
  if not z then return nil end
  local tx, ty = straight(at[1], at[2], z, at[4], at[5])
  local way = trace(at[1], at[2], z, -tx, -ty)
  local long = (#way - 1) * STEP
  if #way == 0 then return nil end
  local seed = floor(abs(at[1] * 7 + at[2] * 13)) % 9973 + 1
  local function rand(a, b)
    seed = (seed * 16807) % 2147483647
    return a + (b - a) * seed / 2147483647
  end
  -- The road `d` metres behind the middle of the car: a frame in its middle that looks at the car, its height, and half its width
  local function road(d)
    local i = max(1, min(#way - 1, floor(d / STEP) + 1))
    local a, b = way[i], way[i + 1] or way[i]
    local t = d / STEP - (i - 1)
    local function mid(p, q) return p + (q - p) * t end
    local wide, off = min(a.l + a.r, b.l + b.r) / 2, mid(a.l - a.r, b.l - b.r) / 2
    local wx, wy = mid(a.f.tx, b.f.tx), mid(a.f.ty, b.f.ty)
    local n = sqrt(wx * wx + wy * wy)
    local f = frameOf(mid(a.f.x, b.f.x) + mid(a.f.nx, b.f.nx) * off, mid(a.f.y, b.f.y) + mid(a.f.ny, b.f.ny) * off, -wx / n, -wy / n)
    return f, height(f.x, f.y, mid(a.z, b.z)) or mid(a.z, b.z), wide
  end
  -- The height of the road beside a frame
  local function on(f, off, along, z)
    local p = point(f, off, along, 0)
    return height(p[1], p[2], z) or z
  end

  -- the white lines, 2 cm above the asphalt and only to be seen
  local ahead = frameOf(at[1], at[2], tx, ty)
  local z0 = way[1].z
  shapes.from({ at[1], at[2], z0 })
  shapes.soft(true)
  local function line(s0, s1, q0, q1)
    local n, m = max(1, ceil((s1 - s0) / 0.5)), max(1, ceil((q1 - q0) / 0.5))
    local function corner(i, k)
      local s, q = s0 + (s1 - s0) * i / n, q0 + (q1 - q0) * k / m
      return point(ahead, q, s, on(ahead, q, s, z0) + 0.02)
    end
    for i = 1, n do
      for k = 1, m do quad(part(WHITE), corner(i - 1, k), corner(i - 1, k - 1), corner(i, k - 1), corner(i, k), SPOT, SPOT, SPOT, SPOT, 0, 0, 1) end
      pace()
    end
  end
  local s = half + 1.7
  local f = frameOf(at[1] + tx * s, at[2] + ty * s, tx, ty)
  local l, r = sides(f, height(f.x, f.y, z0) or z0)
  if l + r > 1.5 then line(s, s + 0.45, 0.12 - r, l - 0.12) end -- the start line, from edge to edge
  local w = min(1.55, l - 0.3, r - 0.3)
  if w > 1 and tx * at[4] + ty * at[5] > 0.985 then -- the box of the grid round the nose of the car
    line(half + 0.55, half + 0.7, -w, w)
    for side = -1, 1, 2 do line(half - 1.1, half + 0.55, side == 1 and w - 0.15 or -w, side == 1 and w or 0.15 - w) end
  end
  emit(true)
  shapes.soft(false)

  -- the barriers
  local d1 = half + 3.4
  if long < d1 + 0.5 then return { long = long, lines = true } end
  f, z, l = road(d1)
  r = l
  shapes.from({ f.x, f.y, z })
  local all = l + r
  local n = max(1, floor(all / 2.4))
  local function up(q, h) return point(f, q, 0, on(f, q, 0, z) + h) end
  for i = 1, n do -- concrete, from edge to edge
    local a, b = -r + all * (i - 1) / n + 0.03, -r + all * i / n - 0.03
    shapes.bar(part(CONCRETE), up(a, -0.05), up(b, -0.05), { { -0.24, 0 }, { -0.24, 0.1 }, { -0.12, 0.25 }, { -0.09, 0.52 }, { 0.09, 0.52 }, { 0.12, 0.25 }, { 0.24, 0.1 }, { 0.24, 0 } })
    if i % 2 == 1 then box(part(LAMP), f, (a + b) / 2, 0, z + 0.5, z + 0.66, 0.16, 0.12, 3) end
  end
  local function board(q, wide, low, high, back, top, bottom, left, right) -- a picture of closed_b, seen from both sides
    for _, look in ipairs({ 1, -1 }) do
      local e = back + 0.03 * look
      quad(part(CLOSED), point(f, q + wide / 2 * look, e, z + low), point(f, q - wide / 2 * look, e, z + low), point(f, q - wide / 2 * look, e, z + high), point(f, q + wide / 2 * look, e, z + high),
        { right, bottom }, { left, bottom }, { left, top }, { right, top }, f.tx * look, f.ty * look, 0)
    end
  end
  if all > 5 then -- one small sign at each edge
    for side = -1, 1, 2 do
      local q, wide = side * (l - 0.75), 1.3
      for leg = -1, 1, 2 do box(part(IRON), f, q + leg * 0.45, -0.1, z, z + 1.3, 0.05, 0.05, 3) end
      board(q, wide, 0.85, 0.85 + wide * 0.36, -0.02, 0.003, 0.372, 0.002, 0.998)
    end
  end
  -- cones in front of them
  local g, y, w1 = road(d1 - 0.75)
  for q = -w1 + 0.7, w1 - 0.6, 1.5 do
    local h = on(g, q, 0, y)
    box(part(RED), g, q, 0, h, h + 0.04, 0.4, 0.4, 2)
    shapes.turned(part(RED), g, q, 0, h + 0.04, { { 0.15, 0 }, { 0.115, 0.2 } }, 9)
    shapes.turned(part(WHITE), g, q, 0, h + 0.04, { { 0.115, 0.2 }, { 0.08, 0.38 } }, 9)
    shapes.turned(part(RED), g, q, 0, h + 0.04, { { 0.08, 0.38 }, { 0.03, 0.64 }, { 0.001, 0.65 } }, 9)
  end
  emit()

  -- the meteor
  local info = { long = long, lines = true }
  local room = 40
  local dc = min(d1 + FREE, long - 7)
  if dc < d1 + 9 then return info end
  for d = dc - 4, dc + 4, 2 do
    local _, _, a = road(d)
    room = min(room, a)
  end
  local R = min(5.4, (room + 0.35) / 1.12)
  if R < 1.8 then return info end
  info.meteor = true
  f, z = road(dc)
  shapes.from({ f.x, f.y, z })
  local parts, wave = 30, rand(0, 6)
  local function around(k, far, h) -- a point of the crater, `h` metres above the road there
    local a = 2 * pi * k / parts
    local p = point(f, far * cos(a), far * sin(a), 0)
    return { p[1], p[2], (height(p[1], p[2], z) or z) + h }
  end
  local rings = {}
  for i, o in ipairs({ { 0.5, 0.12 }, { 0.7, 0.62 }, { 0.86, 0.72 }, { 1.12, -0.06 } }) do
    rings[i] = {}
    for k = 0, parts - 1 do
      local rough = sin(k * 1.7 + wave + i) * 0.5 + sin(k * 2.9 + 2 * i) * 0.5
      rings[i][k] = around(k, R * (o[1] + (i < 4 and 0.05 * rough or 0)), o[2] + (i < 4 and i > 1 and 0.22 * rough or 0))
    end
  end
  local function uv(p, tile) return { p[1] / tile, p[2] / tile } end
  for k = 0, parts - 1 do
    local m = (k + 1) % parts
    for i = 2, #rings do
      local a, b, c, e = rings[i - 1][k], rings[i - 1][m], rings[i][m], rings[i][k]
      quad(part(CRUST), a, b, c, e, uv(a, 6), uv(b, 6), uv(c, 6), uv(e, 6), 0, 0, 1)
    end
    local c, a, b = { f.x, f.y, z + 0.42 }, around(k, R * 0.68, 0.42), around(k + 1, R * 0.68, 0.42)
    local mid = around(k + 0.5, R * 0.68, 0.42)
    quad(part(LAVA), c, a, mid, b, uv(c, 16), uv(a, 16), uv(mid, 16), uv(b, 16), 0, 0, 1)
  end
  pace()
  -- the rock itself: a lumpy ball, part of it above the ground
  local TILE = 5
  local function rock(centre, big, rows, columns, wave)
    local function skin(i, k)
      local b, a = pi * (i / rows - 0.5), 2 * pi * (k % columns) / columns
      local x, y_, h = cos(b) * cos(a), cos(b) * sin(a), sin(b)
      local far = big * (1 + 0.15 * sin(3.1 * x + 2 * y_ + wave) * cos(2.7 * h + x) + 0.08 * sin(6.3 * y_ - 3 * h + wave) + 0.05 * sin(9 * x + 5 * h + wave))
      return { centre[1] + (f.nx * x + f.tx * y_) * far, centre[2] + (f.ny * x + f.ty * y_) * far, centre[3] + h * far * 0.92 }
    end
    local function normal(i, k)
      local near = min(i, rows - 0.5) -- at the top itself all of them are one point
      local a, b, c, e = skin(near, k - 1 + columns), skin(near, k + 1), skin(max(0.5, i - 1), k), skin(min(rows - 0.5, i + 1), k)
      local ux, uy, uz, vx, vy, vz = b[1] - a[1], b[2] - a[2], b[3] - a[3], e[1] - c[1], e[2] - c[2], e[3] - c[3]
      local x, y_, h = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
      local l_ = max(1e-6, sqrt(x * x + y_ * y_ + h * h))
      return { x / l_, y_ / l_, h / l_ }
    end
    local around_ = max(1, floor(2 * pi * big / TILE + 0.5)) -- whole pictures, so that one sees no seam
    for i = 2, rows do
      for k = 0, columns - 1 do
        local a, b, c, e = skin(i - 1, k), skin(i - 1, k + 1), skin(i, k + 1), skin(i, k)
        local u, v = around_ / columns, pi * big / rows / TILE
        quad(part(CRUST), a, b, c, e, { k * u, i * v - v }, { k * u + u, i * v - v }, { k * u + u, i * v }, { k * u, i * v }, a[1] + c[1] - 2 * centre[1], a[2] + c[2] - 2 * centre[2], a[3] + c[3] - 2 * centre[3],
          normal(i - 1, k), normal(i - 1, k + 1), normal(i, k + 1), normal(i, k))
      end
    end
  end
  local big = R * 0.66
  local centre = point(f, 0, 0, z + big * 0.66)
  rock(centre, big, 16, 28, wave)
  emit()
  for _, o in ipairs({ { 0.62, -R - 4.4, 0.95 }, { -0.7, -R - 1.6, 0.6 }, { -0.5, R + 3.4, 0.75 }, { 0.74, R + 1.4, 0.45 } }) do -- pieces that broke off
    local q = o[1] * room
    if dc - o[2] < long - 1 then
      local at_ = point(f, q, o[2], 0)
      rock({ at_[1], at_[2], on(f, q, o[2], z) + o[3] * 0.45 }, o[3], 8, 12, wave + q)
    end
  end
  emit()
  -- plates of the road, lifted at the hole
  for k = 0, 12 do
    local a = 2 * pi * (k + rand(-0.2, 0.2)) / 13
    local far, long_, broad, lift = R * rand(0.9, 1), rand(1.5, 2.3), rand(1.4, 2.2), rand(0.7, 1.6)
    local c, s_ = cos(a), sin(a)
    if abs(c) * (far + long_) < room + 0.2 then
      local h = around(a / (2 * pi) * parts, far + long_, 0)[3]
      local low, high = {}, {}
      for i, o in ipairs({ { far, -0.5, lift }, { far, 0.5, lift * rand(0.7, 1) }, { far + long_, 0.45, 0.06 }, { far + long_, -0.45, 0.06 } }) do
        local p = point(f, c * o[1] - s_ * o[2] * broad, s_ * o[1] + c * o[2] * broad, h + o[3])
        high[i], low[i] = p, { p[1], p[2], p[3] - 0.32 }
      end
      shapes.hull(part(CONCRETE), low, high, 3)
    end
  end
  for _ = 1, 14 do -- pieces of it
    local q, a = rand(-1, 1), rand(-R - 3.5, R + 3.5)
    q = q * (room - 0.5)
    if q * q + a * a > (R * 1.15) ^ 2 then shapes.stone(part(rand(0, 1) < 0.5 and CRUST or CONCRETE), f, q, a, on(f, q, a, z), rand(0.12, 0.42), rand) end
  end
  emit(true)
  alive.smoke({ centre[1], centre[2], centre[3] + big * 0.8 })
  local far = point(f, -R * 0.75, R * 0.2, z + 0.5)
  alive.smoke(far)
  return info
end

-- from outside --------------------------------------------------------------------------------

local function clear()
  stands = false
  alive.clear()
  return shapes.clear()
end

-- at: { x, y, z, tx, ty, half }: where the car stands, where its nose points, and half its length. The work is left to update()
function M.start(at)
  clear()
  M.info, M.problem, M.busy, place = nil, nil, true, at
  job = coroutine.create(function()
    for name, file in pairs(FILES) do
      if not scenetree.findObject(name) then loadJsonMaterialsFile(file) end
      if not scenetree.findObject(name) then error('the game did not load ' .. file) end
    end
    local info = build(at, at[6])
    if not info then
      M.problem = M.NONE
      return
    end
    util.reload()
    M.info, stands = info, true
    log('I', 'endlessRoads', string.format('closed road: %d m of road behind the car%s, %d meshes', info.long, info.meteor and ', meteor' or '', shapes.count()))
  end)
end

-- One frame of work. Returns an error, or nil
function M.update()
  if not job then return end
  sliceEnd = clock() + SLICE
  local ok, err = coroutine.resume(job)
  if ok and coroutine.status(job) ~= 'dead' then return end
  job, M.busy, M.changed = nil, false, true
  if not ok then M.problem = 'The scene could not be built, see the error above.' end
  if not stands then clear() end
  return not ok and tostring(err) or nil
end

function M.stop(leaving)
  job, M.busy, M.info, M.problem = nil, false, nil, nil
  if clear() and not leaving then util.reload() end
end

-- Is this point on the scene that stands, with some room around it?
function M.covers(x, y)
  if not stands then return false end
  local dx, dy = x - place[1], y - place[2]
  local s, q = dx * place[4] + dy * place[5], abs(dy * place[4] - dx * place[5])
  return s < 8 and s > -LONG - 12 and q < 14
end

function M.onLevelEnd() M.stop(true) end

function M.meshes() return shapes.names() end -- for meter.lua

return M
