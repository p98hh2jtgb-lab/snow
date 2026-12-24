-- Endless Roads: the wavy land the car comes down on after the big jump, and that leads down to the bottom.
--
-- shape() turns a line along the way into a surface: some smooth metres where the car lands, then one part after the other with waves
-- that tip the car over, now to one side, now to the other, and with things that move on them: hammers that turn, hammers that swing
-- from above, fists that punch, cannons that shoot balls at the car. build() makes it: grass with a track of earth, on rock and on tall
-- piers. What moves is made by alive.lua, the land below by burnt.lua.

local abs, atan2, ceil, cos, floor, max, min, pi, sin, sqrt = math.abs, math.atan2, math.ceil, math.cos, math.floor, math.max, math.min, math.pi, math.sin, math.sqrt

local M = {}

local PART = 40            -- metres of each kind of ground
local NARROW, WIDE = 9, 18 -- half the width where the car lands and further on
local DIG = 2.4            -- metres the ground lies above the line, so the waves do not reach what is below it
local ROW, COLUMNS = 1.25, 24
local SOLID = 10           -- metres above the ground up to which it is a hill, some more or less so it does not change too often. Higher up it stands on piers
local THICK = 3            -- metres, there
local BANK = 2.8           -- metres of its sides that go up
local KINDS = { 'waves', 'hammers', 'twist', 'cannons', 'swings', 'humps', 'fists', 'twist', 'cannons', 'hammers', 'humps', 'swings' }
M.WIDE = WIDE

-- Metres where the car comes down, more behind a wide gap: it is faster there and flies further than it must
function M.plain(gap) return max(44, 22 + 0.55 * gap) end
function M.least(plain) return plain + 9 * PART + 8 end -- metres for the first nine kinds

-- Which kind of ground lies over which
local OVER = { dirt = 1, rock = 2, grass = 3 }
local function under(a, b, c)
  if OVER[b] < OVER[a] then a = b end
  return OVER[c] < OVER[a] and c or a
end

local function smooth(t)
  t = max(0, min(1, t))
  return t * t * (3 - 2 * t)
end

-- Half the width, `d` metres behind the start of the landing
function M.half(d) return NARROW + (WIDE - NARROW) * smooth((d - 24) / 30) end

-- line(d): the height of the way down, `d` metres behind its start. long: metres of it. plain: see above. ends: it comes to the ground there, so it gets level across.
-- Returns surface(d, q), the height q metres to the left of the middle, and kind(d, q), what it is made of: 'dirt', 'grass' or 'rock'
function M.shape(line, long, ends, plain)
  local function part(d) -- which kind, how far into it in metres, how much of it
    local i = floor((d - plain) / PART)
    if i < 0 then return nil, 0, 0 end
    local t = d - plain - i * PART
    return KINDS[i % #KINDS + 1], t, smooth(t / 6) * smooth((PART - t) / 6) * smooth((long - 10 - d) / 12) * (0.85 + 0.35 * min(1, d / 300))
  end
  local function surface(d, q)
    local tail = ends and smooth((long - d) / 9) or 1
    local rough = smooth((d - plain + 4) / 14) * tail
    local z = line(d) + DIG * rough + (0.05 * sin(d * 0.83 + q * 0.71) + 0.04 * sin(q * 1.3 - d * 0.37 + 2)) * rough
    local kind, t, much = part(d)
    if kind == 'waves' then z = z + 1.15 * much * sin(2 * pi * t / 13.3 + 0.05 * q)
    elseif kind == 'twist' then z = z + 1.75 * much * sin(2 * pi * t / 16) * max(-1, min(1, q / 6)) + 0.35 * much * sin(2 * pi * t / 8)
    elseif kind == 'humps' then z = z + 1.05 * much * sin(2 * pi * t / 11.4) * cos(2 * pi * q / 12)
    elseif kind == 'cannons' then z = z + 0.8 * much * sin(2 * pi * t / 20 + 0.12 * q)
    elseif kind == 'swings' then z = z + 0.55 * much * sin(2 * pi * t / 13.3)
    elseif kind then z = z + 0.2 * much * sin(2 * pi * t / 10) end
    local bank = smooth((abs(q) - M.half(d) + BANK) / BANK) * tail
    if bank > 0 then z = z + bank * (1.3 + 0.7 * rough + (0.25 * sin(d * 0.21 + q) + 0.2 * sin(d * 0.13 + 2)) * min(1, d / 6)) end
    return z
  end
  local function kind(d, q)
    if abs(q) > M.half(d) - 0.8 + 0.5 * sin(d * 0.5 + q) then return 'rock' end
    local track = 4.6 + 0.8 * sin(d * 0.19) + 0.5 * sin(d * 0.53 + q)
    return abs(q - 3.2 * sin(d * 0.045) * smooth((d - plain) / 30)) < track and 'dirt' or 'grass'
  end
  return surface, kind
end

-- p: the jump, with first (metres from the car to where this begins), long (metres of it), plain and what shape() gives.
-- at(p, s): the frame there. ground(x, y, z): height of what is below z. shapes.pace(): lets the game draw when the time is up.
-- mat: { dirt, grass, rock, stripe, hazard, iron, white, red, blue, rubber, lamp }, the names of the materials. alive: see alive.lua.
-- Leaves behind p.solid(d): whether it is a hill there, and p.gantries: { d, height } of the arches a sign can hang from
function M.build(shapes, p, at, ground, mat, alive)
  local quad, point, box, beam, part, stone, tube, turned = shapes.quad, shapes.point, shapes.box, shapes.beam, shapes.part, shapes.stone, shapes.tube, shapes.turned
  local long, first, surface = p.long, p.first, p.surface
  local seed = floor(abs(p.x * 7 + p.y * 13)) % 9973 + 1
  local function rand(a, b) -- the same jump always has the same stones
    seed = (seed * 16807) % 2147483647
    return a + (b - a) * seed / 2147483647
  end
  local function here(d, q) -- the frame `d` metres behind the start, and the height
    d = max(0, min(long, d))
    return at(p, first + d), surface(d, q or 0)
  end

  local rows, n = {}, ceil(long / ROW)
  for i = 0, n do
    local d = min(long, i * ROW)
    local f, w = at(p, first + d), M.half(d)
    local row = { f = f, d = d, w = w, kinds = {} }
    for k = 0, COLUMNS do
      local q = w * (2 * k / COLUMNS - 1)
      local z = surface(d, q)
      local e = 0.6
      local d0, d1 = max(0, d - e), min(long, d + e)
      local along, across = (surface(d1, q) - surface(d0, q)) / (d1 - d0), (surface(d, q + e) - surface(d, q - e)) / (2 * e)
      local l = sqrt(1 + along * along + across * across)
      local c = point(f, q, 0, z)
      row.kinds[k] = p.kind(d, q)
      row[k] = { c, { c[1] / 6, c[2] / 6 }, { -(f.tx * along + f.nx * across) / l, -(f.ty * along + f.ny * across) / l, 1 / l }, q }
    end
    row.under = {} -- what is below its sides
    for side = -1, 1, 2 do
      local c = point(f, (w + 0.5) * side, 0, row[side == 1 and COLUMNS or 0][1][3])
      row.under[side] = ground(c[1], c[2], c[3] - 0.2)
    end
    row.low = min(row.under[-1], row.under[1])
    row.base = surface(d, 0)
    row.solid = row.base - row.low < SOLID + (i > 0 and (rows[i - 1].solid and 1.5 or -1.5) or 0)
    rows[i] = row
    shapes.pace()
  end
  p.solid = function(d)
    for i = 1, n do if rows[i].d >= d then return rows[i].solid and rows[i - 1].solid end end
    return rows[n].solid
  end

  local function skirt(row, side) -- the rock at one side, from the top down
    local top = row[side == 1 and COLUMNS or 0][1]
    local z, d, w = top[3], row.d, row.w
    local rugged = 0.55 * sin(d * 1.3 + side) + 0.4 * sin(d * 2.9 + 2 * side)
    if row.solid then
      local foot = min(z, row.under[side]) - 0.8
      local h = z - foot
      return top, point(row.f, (w + 0.35 * h * 0.5 + 0.5 * rugged * min(1, h / 3)) * side, 0, z - h * 0.45), point(row.f, (w + 0.35 * h) * side, 0, foot)
    end
    return top, point(row.f, (w + 0.4 + 0.6 * rugged) * side, 0, z - 2.2), point(row.f, (w - 3.4 + 0.8 * rugged) * side, 0, min(row.base, z) - THICK - 0.8 * rugged)
  end
  local TILE = 6
  local function wall(p1, p2, p3, p4, d0, d1, ox, oy, oz)
    quad(part(mat.rock), p1, p2, p3, p4, { d0 / TILE, p1[3] / TILE }, { d1 / TILE, p2[3] / TILE }, { d1 / TILE, p3[3] / TILE }, { d0 / TILE, p4[3] / TILE }, ox, oy, oz)
  end
  local function across(row, ahead, bottom) -- closes it: a face over the whole width, from the surface down
    for k = 1, COLUMNS do
      local a, b = row[k - 1], row[k]
      wall({ a[1][1], a[1][2], bottom }, { b[1][1], b[1][2], bottom }, b[1], a[1], a[4], b[4], row.f.tx * ahead, row.f.ty * ahead, 0)
    end
  end

  -- A pier: a crooked column of rock, wide at its head and at its foot
  local function pier(row)
    local z0, z1, sides = row.low - 1.5, row.base - THICK + 0.7, 10
    local count = max(2, ceil((z1 - z0) / 7))
    local rings, turn = {}, rand(0, 6)
    for i = 0, count do
      local t = i / count
      local flare = 0.62 + 0.36 * smooth((t - 0.72) / 0.28) + 0.22 * smooth((0.25 - t) / 0.25)
      rings[i] = {}
      for k = 0, sides - 1 do
        local a = 2 * pi * k / sides + turn
        local r = (i == count and 1 or rand(0.82, 1.18)) * flare
        rings[i][k] = point(row.f, row.w * 0.92 * r * cos(a), 4.6 * r * sin(a), z0 + (z1 - z0) * t)
      end
    end
    for i = 1, count do
      for k = 0, sides - 1 do
        local m = (k + 1) % sides
        local a, b, c, d = rings[i - 1][k], rings[i - 1][m], rings[i][m], rings[i][k]
        local u0, u1 = k * 0.8, (k + 1) * 0.8
        quad(part(mat.rock), a, b, c, d, { u0, a[3] / TILE }, { u1, b[3] / TILE }, { u1, c[3] / TILE }, { u0, d[3] / TILE }, a[1] + b[1] - 2 * row.f.x, a[2] + b[2] - 2 * row.f.y, 0)
      end
    end
  end

  local pillar = 6
  for i = 1, n do
    local a, b = rows[i - 1], rows[i]
    if not shapes.origin() or i == 1 or floor(a.d / 80) ~= floor(rows[max(0, i - 2)].d / 80) then shapes.from({ a.f.x, a.f.y, a.base }) end
    for k = 1, COLUMNS do
      local c1, c2, c3, c4 = a[k - 1], a[k], b[k], b[k - 1]
      -- where two kinds meet the face is cut from corner to corner, the way that leaves more of the upper one, so there are no steps
      local k1, k2, k3, k4 = a.kinds[k - 1], a.kinds[k], b.kinds[k], b.kinds[k - 1]
      if k1 == k2 and k2 == k3 and k3 == k4 then
        quad(part(mat[k1]), c1[1], c2[1], c3[1], c4[1], c1[2], c2[2], c3[2], c4[2], 0, 0, 1, c1[3], c2[3], c3[3], c4[3])
      else
        local x1, x2, y1, y2 = under(k1, k2, k3), under(k1, k3, k4), under(k1, k2, k4), under(k2, k3, k4)
        if OVER[x1] + OVER[x2] >= OVER[y1] + OVER[y2] then
          shapes.tri(part(mat[x1]), c1, c2, c3)
          shapes.tri(part(mat[x2]), c1, c3, c4)
        else
          shapes.tri(part(mat[y1]), c1, c2, c4)
          shapes.tri(part(mat[y2]), c2, c3, c4)
        end
      end
    end
    for side = -1, 1, 2 do
      local a1, a2, a3 = skirt(a, side)
      local b1, b2, b3 = skirt(b, side)
      local ox, oy = a.f.nx * side, a.f.ny * side
      wall(a2, b2, b1, a1, a.d, b.d, ox, oy, 0.05)
      wall(a3, b3, b2, a2, a.d, b.d, ox, oy, a.solid and 0.05 or -0.4)
    end
    if not (a.solid and b.solid) then
      local _, _, l0 = skirt(a, 1)
      local _, _, r0 = skirt(a, -1)
      local _, _, l1 = skirt(b, 1)
      local _, _, r1 = skirt(b, -1)
      quad(part(mat.rock), l0, r0, r1, l1, { a.w / TILE, a.d / TILE }, { -a.w / TILE, a.d / TILE }, { -b.w / TILE, b.d / TILE }, { b.w / TILE, b.d / TILE }, 0, 0, -1)
      if a.solid ~= b.solid then -- the hill ends here
        local row, ahead = a.solid and a or b, a.solid and 1 or -1
        local g = row.low - 0.8
        local w = row.w - 1.2
        wall(point(row.f, w, 0, g), point(row.f, -w, 0, g), point(row.f, -w, 0, row.base - 0.9), point(row.f, w, 0, row.base - 0.9), 0, 2 * w, row.f.tx * ahead, row.f.ty * ahead, 0)
      elseif a.d >= pillar and a.low > -900 then
        pier(a)
        pillar = a.d + 27
      end
    end
    shapes.emit()
  end
  local a, b = rows[0], rows[n]
  shapes.from({ a.f.x, a.f.y, a.base })
  across(a, -1, a.solid and a.low - 0.8 or a.base - THICK)
  if not p.ends then across(b, 1, b.solid and b.low - 0.8 or b.base - THICK) end

  -- What stands on it ---------------------------------------------------------------------------

  local function whereIs(x, y) -- metres behind the start of the landing, and to the left
    local dx, dy = x - p.x, y - p.y
    return dx * p.tx + dy * p.ty - first, dy * p.tx - dx * p.ty
  end
  local function floorAt(x, y)
    local d, q = whereIs(x, y)
    if d >= 0 and d <= long and abs(q) < M.half(d) then return surface(d, q) end
  end
  -- Something round from `a` to `b` with rounded ends, r its radius. (sx, sy) is level and across it
  local function capsule(material, a, b, r, sx, sy, sides)
    local points, radii = {}, {}
    local dx, dy, dz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
    for i, o in ipairs({ { 0, 0.02 }, { 0.02, 0.72 }, { 0.12, 1 }, { 0.88, 1 }, { 0.98, 0.72 }, { 1, 0.02 } }) do
      points[i], radii[i] = { a[1] + dx * o[1], a[2] + dy * o[1], a[3] + dz * o[1] }, r * o[2]
    end
    tube(part(material), points, radii, sides or 12, sx, sy, true)
  end
  local function ball(c, r, one, two)
    local f = at(p, first)
    for half, material in ipairs({ one, two }) do
      local points, radii = {}, {}
      for i = 0, 3 do
        local a = pi * (half - 1 + i / 3) / 2
        points[i + 1], radii[i + 1] = { c[1], c[2], c[3] - r * cos(a) }, max(0.02, r * sin(a))
      end
      tube(part(material), points, radii, 10, f.nx, f.ny)
    end
  end

  -- An arch of a round bar over the way
  p.gantries = {}
  local function arch(d, material)
    local f, w = at(p, first + d), M.half(d) - 1.6
    local l, r = surface(d, w), surface(d, -w)
    local high = max(l, r) + 9.6
    local points = {}
    for i = 0, 14 do
      local a = pi * i / 14
      local s = sin(a)
      local foot = l + (r - l) * (1 - cos(a)) / 2 - 0.6
      points[i + 1] = point(f, w * cos(a), 0, foot + (high - foot) * s ^ 0.55)
    end
    tube(part(material), points, 0.6, 10, f.tx, f.ty, true)
    for way, z in pairs({ [1] = l, [-1] = r }) do box(part(mat.iron), f, w * way, 0, z - 1.2, z + 0.35, 1.9, 1.9, 2) end
    p.gantries[#p.gantries + 1] = { d, high - 0.5 }
  end

  -- A hammer with a head at both ends that turns level with the ground, on a drum
  local function hammer(d, q, speed, phase)
    local f, z = here(d, q)
    local slope = (surface(d + 3, q) - surface(d - 3, q)) / 6
    local l = sqrt(1 + slope * slope)
    local t, u = { f.tx / l, f.ty / l, slope / l }, { -f.tx * slope / l, -f.ty * slope / l, 1 / l }
    turned(part(mat.hazard), f, q, 0, z - 0.8, { { 1.15, 0 }, { 1.15, 1.25 }, { 0.75, 1.45 }, { 0.55, 1.5 } }, 12)
    local c = { f.x + f.nx * q + u[1] * 1.25, f.y + f.ny * q + u[2] * 1.25, z + u[3] * 1.25 }
    local function on(off, along, up) return { c[1] + f.nx * off + t[1] * along + u[1] * up, c[2] + f.ny * off + t[2] * along + u[2] * up, c[3] + t[3] * along + u[3] * up } end
    local ARM, heads = 5.4, {}
    for way = -1, 1, 2 do
      heads[#heads + 1] = { { f.nx * ARM * way, f.ny * ARM * way, 0 }, 1.15 }
      heads[#heads + 1] = { { f.nx * ARM * way * 0.55, f.ny * ARM * way * 0.55, 0 }, 0.45 }
    end
    alive.mover({ c = c, kind = 'spin', axis = u, speed = speed, phase = phase, heads = heads, make = function()
      capsule(mat.iron, on(0, 0, -0.35), on(0, 0, 0.75), 0.55, f.nx, f.ny)
      tube(part(mat.white), { on(-ARM, 0, 0), on(0, 0, 0), on(ARM, 0, 0) }, 0.2, 8, f.tx, f.ty)
      for way = -1, 1, 2 do capsule(mat.stripe, on(ARM * way, -1.35, 0), on(ARM * way, 1.35, 0), 0.85, f.nx, f.ny) end
    end })
  end

  -- A hammer that swings from side to side under a beam
  local function swing(d, time, phase)
    local f, z = here(d, 0)
    local HIGH, ARM, POST = 8.8, 7.3, 9.4
    for way = -1, 1, 2 do
      local g = surface(d, POST * way)
      box(part(mat.iron), f, POST * way, 0, g - 1, g + 0.5, 1.7, 1.7, 2)
      tube(part(mat.stripe), { point(f, POST * way, 0, g + 0.3), point(f, (POST - 0.7) * way, 0, z + HIGH) }, 0.38, 8, f.tx, f.ty, true)
    end
    capsule(mat.iron, point(f, POST + 0.4, 0, z + HIGH), point(f, -POST - 0.4, 0, z + HIGH), 0.42, f.tx, f.ty, 8)
    alive.mover({ c = point(f, 0, 0, z + HIGH), kind = 'swing', axis = { f.tx, f.ty, 0 }, angle = 1.05, time = time, phase = phase,
      heads = { { { 0, 0, -ARM }, 1.35 }, { { 0, 0, -ARM * 0.6 }, 0.4 } }, make = function()
        tube(part(mat.white), { point(f, 0, 0, z + HIGH + 0.5), point(f, 0, 0, z + HIGH - ARM) }, 0.2, 8, f.nx, f.ny)
        capsule(mat.hazard, point(f, -1.5, 0, z + HIGH - ARM), point(f, 1.5, 0, z + HIGH - ARM), 1.05, f.tx, f.ty)
      end })
  end

  -- A fist on a long bar that comes out of a block as soon as a car is in front of it. side: 1 on the left
  local function fist(d, q, side)
    local FAR, DEEP = 5, 5.4
    local f, z = here(d, q * side)
    local g = min(surface(d, q * side), surface(d, (q + DEEP) * side))
    box(part(mat.hazard), f, (q + DEEP / 2) * side, 0, g - 1, z + 2.5, DEEP, 2.6, 2)
    box(part(mat.iron), f, (q + DEEP / 2) * side, 0, z + 2.5, z + 2.75, DEEP + 0.3, 2.9, 3)
    local c = point(f, (q - 0.4) * side, 0, z + 1.15)
    local way = { -f.nx * side, -f.ny * side, 0 }
    local function out(m, up) return { c[1] + way[1] * m, c[2] + way[2] * m, c[3] + (up or 0) } end
    alive.mover({ c = c, kind = 'punch', way = way, far = FAR, heads = { { { way[1] * 0.4, way[2] * 0.4, 0 }, 1.2 } },
      sees = function(x, y)
        local e, o = whereIs(x, y)
        o = o * side
        return abs(e - d) < 2.6 and o < q and o > q - FAR - 2.5
      end, make = function()
        beam(part(mat.iron), out(-DEEP), out(0), 0.34, 0.34, 3)
        tube(part(mat.white), { out(-0.35), out(-0.3), out(0.05) }, { 0.1, 0.62, 0.68 }, 12, f.tx, f.ty)
        tube(part(mat.red), { out(0), out(0.25), out(0.7), out(1.15), out(1.4), out(1.48) }, { 0.72, 0.95, 1.1, 1.0, 0.6, 0.02 }, 14, f.tx, f.ty)
        capsule(mat.red, point({ x = c[1], y = c[2], tx = way[1], ty = way[2], nx = f.tx, ny = f.ty }, 0.55, 0.25, c[3] + 0.75), point({ x = c[1], y = c[2], tx = way[1], ty = way[2], nx = f.tx, ny = f.ty }, 0.35, 1.05, c[3] + 0.75), 0.36, f.tx, f.ty, 8)
      end })
  end

  -- A cannon that turns to the car, on a drum
  local function cannon(d, q)
    local f, z = here(d, q)
    turned(part(mat.stripe), f, q, 0, z - 1, { { 1.7, 0 }, { 1.7, 1.6 }, { 1.35, 1.75 }, { 0.6, 1.8 } }, 14)
    local c = point(f, q, 0, z + 1.75)
    local function on(back, off, up) return point(f, q + off, -back, c[3] + up) end
    alive.cannon({ c = c, look = atan2(-f.ty, -f.tx), floor = floorAt,
      sees = function(x, y)
        local e, o = whereIs(x, y)
        return e > 8 and e < d - 4 and e > d - 80 and abs(o) < WIDE + 1
      end, make = function()
        tube(part(mat.iron), { on(-1.3, 0, -0.12), on(-1.15, 0, -0.1), on(-0.6, 0, -0.05), on(1.9, 0, 0.35), on(1.95, 0, 0.36), on(2.5, 0, 0.45), on(2.5, 0, 0.45), on(1.6, 0, 0.3) },
          { 0.05, 0.7, 0.98, 0.9, 1.12, 1.12, 0.84, 0.8 }, 14, f.nx, f.ny)
        for way = -1, 1, 2 do capsule(mat.red, on(0, 0.95 * way, -0.15), on(0, 1.35 * way, -0.15), 0.72, f.tx, f.ty) end
      end, ball = function() ball(c, 0.8, mat.red, mat.white) end })
  end

  local stop = p.ends and long - 14 or long - 6
  local d = 0
  while d < stop do -- the edges
    local f, z = here(d)
    shapes.from({ f.x, f.y, z })
    local till = min(stop, d + 60)
    while d < till do
      for side = -1, 1, 2 do
        local d_ = d + rand(0, 4)
        local g, h = here(d_, (M.half(d) - 0.4) * side)
        stone(part(mat.rock), g, (M.half(d) - 0.4) * side, 0, h, rand(0.45, d > p.plain and 1.2 or 0.7), rand)
      end
      d = d + rand(6, 10)
      shapes.emit()
    end
  end
  for i = 0, floor((stop - p.plain) / PART) do
    local kind, from = KINDS[i % #KINDS + 1], p.plain + i * PART
    local f, z = here(from)
    shapes.from({ f.x, f.y, z })
    if from + PART < stop then
      arch(from + 0.5, i % 2 == 0 and mat.stripe or mat.hazard)
      local way = i % 4 < 2 and 1 or -1
      if kind == 'hammers' then
        hammer(from + 10, 5.2 * way, 1.9, 0)
        hammer(from + 21, -5.2 * way, -2.2, 0.2)
        hammer(from + 32, 4 * way, 2.4, 0.4)
      elseif kind == 'swings' then
        for k = 0, 2 do swing(from + 9 + k * 11, 3.4 - 0.3 * k, k * 0.3) end
      elseif kind == 'fists' then
        for k = 0, 4 do fist(from + 7 + k * 6.6, 5.4, (k % 2 == 0 and 1 or -1) * way) end
      elseif kind == 'cannons' then
        cannon(from + 35, 12.6)
        cannon(from + 35, -12.6)
      elseif kind == 'humps' then
        hammer(from + 34, 0, 2 * way, 0.1)
      end
    end
    shapes.emit()
  end
  shapes.emit(true)
end

return M
