-- Endless Roads: the wavy road the car comes down on after the big jump, and that leads down to the bottom.
--
-- shape() turns a line along the way into a surface: some smooth metres where the car lands, then one part after the other with waves
-- that tip the car over, now to one side, now to the other. build() makes it: old cracked asphalt with worn lines, on rock and on tall
-- piers, with red and white barriers on both sides, and cannons on towers behind them that shoot balls at the car. What moves is made
-- by alive.lua, the land below by burnt.lua.

local abs, atan2, ceil, cos, floor, max, min, pi, sin, sqrt = math.abs, math.atan2, math.ceil, math.cos, math.floor, math.max, math.min, math.pi, math.sin, math.sqrt

local M = {}

local PART = 40             -- metres of each kind of waves
local NARROW, WIDE = 12, 21 -- half the width where the car lands and further on, up to the edge behind the barriers
local BARRIER = 1.5         -- metres from the edge to the middle of the barriers
local LINE = 2.7            -- and to the white line
local DIG = 2.4             -- metres the road lies above the line, so the waves do not reach what is below it
local ROW = 1.25
local INNER = 10            -- columns of asphalt between the dashes in the middle and a white line
local EDGE, SIDE = INNER + 1, INNER + 3 -- the columns with the white line and with the earth behind the barriers, counted from the middle
local MIDDLE = SIDE + 1
local COLUMNS = 2 * SIDE + 1
local SOLID = 10            -- metres above the ground up to which it is a hill, some more or less so it does not change too often. Higher up it stands on piers
local THICK = 3             -- metres, there
local TARMAC = 8            -- metres of the picture of the asphalt
local KINDS = { 'waves', 'cannons', 'twist', 'humps', 'cannons', 'slant', 'twist', 'waves', 'cannons', 'ripples', 'humps', 'slant' }
M.WIDE = WIDE
M.PART = PART

-- Metres where the car comes down, more behind a wide gap: it is faster there and flies further than it must
function M.plain(gap) return max(44, 22 + 0.55 * gap) end
function M.least(plain) return plain + 9 * PART + 8 end -- metres for the first nine kinds

local function smooth(t)
  t = max(0, min(1, t))
  return t * t * (3 - 2 * t)
end

-- Half the width, `d` metres behind the start of the landing
function M.half(d) return NARROW + (WIDE - NARROW) * smooth((d - 24) / 30) end

-- line(d): the height of the way down, `d` metres behind its start. long: metres of it. plain: see above. ends: it comes to the ground there, so it gets level across.
-- Returns surface(d, q), the height q metres to the left of the middle
function M.shape(line, long, ends, plain, kinds)
  kinds = kinds or KINDS
  local function part(d) -- which kind, how far into it in metres, how much of it
    local i = floor((d - plain) / PART)
    if i < 0 then return nil, 0, 0 end
    local t = d - plain - i * PART
    return kinds[i % #kinds + 1], t, smooth(t / 6) * smooth((PART - t) / 6) * smooth((long - 10 - d) / 12) * (0.85 + 0.35 * min(1, d / 300))
  end
  return function(d, q)
    local tail = ends and smooth((long - d) / 9) or 1
    local rough = smooth((d - plain + 4) / 14) * tail
    local z = line(d) + DIG * rough + (0.05 * sin(d * 0.83 + q * 0.31) + 0.03 * sin(q * 0.9 - d * 0.37 + 2)) * rough
    local kind, t, much = part(d)
    if kind == 'waves' then z = z + 1.15 * much * sin(2 * pi * t / 13.3 + 0.05 * q)
    elseif kind == 'twist' then z = z + 1.75 * much * sin(2 * pi * t / 16) * max(-1, min(1, q / 8)) + 0.35 * much * sin(2 * pi * t / 8)
    elseif kind == 'humps' then z = z + 1.0 * much * sin(2 * pi * t / 11.4) * cos(2 * pi * q / 15)
    elseif kind == 'cannons' then z = z + 0.8 * much * sin(2 * pi * t / 20 + 0.12 * q)
    elseif kind == 'slant' then z = z + 1.0 * much * sin(2 * pi * (t + 0.55 * q) / 15)
    elseif kind == 'ripples' then z = z + 0.42 * much * sin(2 * pi * t / 6.7) + 0.3 * much * sin(2 * pi * t / 20) end
    return z
  end
end

-- p: the jump, with first (metres from the car to where this begins), long (metres of it), plain and surface.
-- at(p, s): the frame there. ground(x, y, z): height of what is below z. shapes.pace(): lets the game draw when the time is up.
-- mat: { road, line, dirt, rock, barrier, block, stone, iron, dark, wood, red, lava }, the names of the materials. alive: see alive.lua.
-- Leaves behind p.solid(d): whether it is a hill there
function M.build(shapes, p, at, ground, mat, alive)
  local quad, point, part, stone, tube, turned = shapes.quad, shapes.point, shapes.part, shapes.stone, shapes.tube, shapes.turned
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

  -- How far to the left the corners of a row lie, from the right edge to the left one: a narrow column in the middle for the dashes, one at each side for the line
  local function corners(w)
    local list, inner = {}, w - LINE - 0.11
    for k = 0, SIDE do
      local q
      if k <= INNER then q = 0.1 + (inner - 0.1) * k / INNER
      elseif k == EDGE then q = inner + 0.22
      elseif k == EDGE + 1 then q = w - 0.75
      else q = w end
      list[MIDDLE + k], list[MIDDLE - 1 - k] = q, -q
    end
    return list
  end

  local rows, n = {}, ceil(long / ROW)
  for i = 0, n do
    local d = min(long, i * ROW)
    local f, w = at(p, first + d), M.half(d)
    local row = { f = f, d = d, w = w }
    local places = corners(w)
    for k = 0, COLUMNS do
      local q = places[k]
      local z = surface(d, q)
      local e = 0.6
      local d0, d1 = max(0, d - e), min(long, d + e)
      local along, across = (surface(d1, q) - surface(d0, q)) / (d1 - d0), (surface(d, q + e) - surface(d, q - e)) / (2 * e)
      local l = sqrt(1 + along * along + across * across)
      row[k] = { point(f, q, 0, z), { q / TARMAC, d / TARMAC }, { -(f.tx * along + f.nx * across) / l, -(f.ty * along + f.ny * across) / l, 1 / l }, q }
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
      local off = abs(k - MIDDLE)
      local material = off == 0 and (a.d + 0.1) % 10 < 5 and mat.line or off == EDGE and mat.line or off == SIDE and mat.dirt or mat.road
      quad(part(material), c1[1], c2[1], c3[1], c4[1], c1[2], c2[2], c3[2], c4[2], 0, 0, 1, c1[3], c2[3], c3[3], c4[3])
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

  -- The barriers: one after the other from the landing to the bottom, a red one, a white one
  local LONG, GAP = 2, 0.05
  local OUTLINE = { { 0.31, -0.35, 0 }, { 0.31, 0.2, 0.18 }, { 0.17, 0.46, 0.42 }, { 0.12, 0.98, 0.93 }, { 0.05, 1.05, 1 } } -- half its width, its height, how far up the picture that is
  local function barrier(d0, side, red)
    local function ring(d, u)
      local f, q = at(p, first + d), (M.half(d) - BARRIER) * side
      local z = surface(d, q)
      local slope = (surface(d, q + 0.3) - surface(d, q - 0.3)) / 0.6
      local r = {}
      for i, o in ipairs(OUTLINE) do
        for way = -1, 1, 2 do
          r[i * way] = { point(f, q + o[1] * way - slope * o[2], 0, z + slope * o[1] * way + o[2]), { u, max(0.004, min(0.996, o[3])) } }
        end
      end
      return r, f
    end
    local u = red and 0 or 0.5
    local r0, f = ring(d0, u + 0.002)
    local r1 = ring(d0 + LONG, u + 0.498)
    local list = part(mat.barrier)
    for way = -1, 1, 2 do
      for i = 2, #OUTLINE do
        local a1, a2, b1, b2 = r0[(i - 1) * way], r0[i * way], r1[(i - 1) * way], r1[i * way]
        quad(list, a1[1], b1[1], b2[1], a2[1], a1[2], b1[2], b2[2], a2[2], f.nx * way, f.ny * way, i == 2 and 0 or 0.3)
      end
    end
    local t = #OUTLINE
    quad(list, r0[-t][1], r0[t][1], r1[t][1], r1[-t][1], r0[-t][2], { r0[t][2][1], 0.97 }, { r1[t][2][1], 0.97 }, r1[-t][2], 0, 0, 1)
    for e, r in ipairs({ r0, r1 }) do -- its ends, plain red or white
      local ahead, spot = e == 1 and -1 or 1, { u + 0.25, 0.4 }
      for i = 2, #OUTLINE do quad(list, r[1 - i][1], r[i - 1][1], r[i][1], r[-i][1], spot, spot, spot, spot, f.tx * ahead, f.ty * ahead, 0) end
    end
  end

  local function whereIs(x, y) -- metres behind the start of the landing, and to the left
    local dx, dy = x - p.x, y - p.y
    return dx * p.tx + dy * p.ty - first, dy * p.tx - dx * p.ty
  end
  local function floorAt(x, y)
    local d, q = whereIs(x, y)
    if d >= 0 and d <= long and abs(q) < M.half(d) then return surface(d, q) end
  end
  -- A ball that comes to the barriers: what is left of its speed. radius: its own
  local function bounce(x, y, z, vx, vy, radius)
    local d, q = whereIs(x, y)
    if d < 0 or d > long then return vx, vy end
    local side, off = q > 0 and 1 or -1, abs(q) - (M.half(d) - BARRIER - 0.15 - radius)
    local out = (vy * p.tx - vx * p.ty) * side -- how fast it goes to that side
    if off < 0 or off > 1.6 or out <= 0 or z > surface(d, q) + 1.05 + radius then return vx, vy end
    return vx + p.ty * side * out * 1.6, vy - p.tx * side * out * 1.6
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
  local function ball(c, r) -- iron with a red belt, so one sees it roll
    local f = at(p, first)
    for i, o in ipairs({ { -90, -26, mat.iron }, { -26, 26, mat.red }, { 26, 90, mat.iron } }) do
      local points, radii = {}, {}
      local steps = i == 2 and 2 or 3
      for k = 0, steps do
        local a = (o[1] + (o[2] - o[1]) * k / steps) * pi / 180
        points[k + 1], radii[k + 1] = { c[1], c[2], c[3] + r * sin(a) }, max(0.02, r * cos(a))
      end
      tube(part(o[3]), points, radii, 14, f.nx, f.ny)
    end
  end

  -- A cannon on a round tower beside the road. It turns to the car, jumps back when it shoots, and there is fire at its end. side: 1 on the left
  local BORE, SPOT = 0.92, { 0.5, 0.5 }
  local function cannon(d, side)
    local q = (M.half(d) + 1.2) * side
    local f, z = here(d, (abs(q) - 1.5) * side)
    local low = ground(f.x + f.nx * (q + 2 * side), f.y + f.ny * (q + 2 * side), z - 0.5)
    local foot = z - low < 14 and { { 2.75, low - z - 1 }, { 2.5, -0.4 } } or { { 0.3, -7.5 }, { 1.5, -5.2 }, { 2.4, -2.6 }, { 2.5, -0.4 } } -- else it hangs at the side of the road
    turned(part(mat.block), f, q, 0, z, foot, 16)
    turned(part(mat.block), f, q, 0, z, { { 2.5, -0.4 }, { 2.5, 1.9 } }, 16)
    turned(part(mat.stone), f, q, 0, z, { { 2.5, 1.9 }, { 2.95, 2.15 }, { 2.95, 2.55 }, { 2.75, 2.6 }, { 0.05, 2.64 } }, 16)
    local c = point(f, q, 0, z + 4.15)
    local function on(back, off, up) return point(f, q + off, -back, c[3] + up) end
    local MOUTH = 3.1
    alive.cannon({ c = c, look = atan2(-f.ty, -f.tx), mouth = MOUTH, floor = floorAt, bounce = bounce,
      sees = function(x, y)
        local e, o = whereIs(x, y)
        return e > 8 and e < d + 6 and e > d - 95 and abs(o) < WIDE + 1
      end, make = function()
        -- the barrel, thick at its back, with rings
        tube(part(mat.iron), { on(-1.95, 0, -0.1), on(-1.9, 0, -0.1), on(-1.6, 0, -0.08), on(-1.5, 0, -0.07), on(-1.25, 0, -0.05), on(-1.1, 0, -0.04), on(0.2, 0, 0.04), on(0.25, 0, 0.04), on(0.5, 0, 0.06), on(0.55, 0, 0.06), on(2.55, 0, 0.18),
          on(2.62, 0, 0.18), on(MOUTH, 0, 0.21) },
          { 0.05, 0.28, 0.34, 0.9, 1.16, 1.2, 1.08, 1.17, 1.17, 1.06, 0.96, 1.14, 1.2 }, 16, f.nx, f.ny)
        for k = 0, 15 do -- and hollow
          local a0, a1 = 2 * pi * k / 16, 2 * pi * (k + 1) / 16
          local function rim(back, radius, a_) return on(back, radius * cos(a_), 0.21 + radius * sin(a_)) end
          local m0, m1 = rim(MOUTH, BORE, a0), rim(MOUTH, BORE, a1)
          quad(part(mat.iron), rim(MOUTH, 1.2, a0), rim(MOUTH, 1.2, a1), m1, m0, SPOT, SPOT, SPOT, SPOT, -f.tx, -f.ty, 0)
          local ox, oy, oz = -f.nx * cos((a0 + a1) / 2), -f.ny * cos((a0 + a1) / 2), -sin((a0 + a1) / 2)
          quad(part(mat.dark), m0, m1, rim(MOUTH - 0.6, BORE, a1), rim(MOUTH - 0.6, BORE, a0), SPOT, SPOT, SPOT, SPOT, ox, oy, oz)
          if k % 2 == 0 then quad(part(mat.dark), rim(MOUTH - 0.6, BORE, a0), rim(MOUTH - 0.6, BORE, a1), rim(MOUTH - 0.6, BORE, 2 * a1 - a0), on(MOUTH - 0.6, 0, 0.21), SPOT, SPOT, SPOT, SPOT, -f.tx, -f.ty, 0) end
        end
        capsule(mat.iron, on(-1.9, 0, -0.1), on(-2.5, 0, -0.12), 0.3, f.nx, f.ny, 10)
        capsule(mat.iron, on(0, -1.5, -0.05), on(0, 1.5, -0.05), 0.24, f.tx, f.ty, 8)
        for way = -1, 1, 2 do -- the carriage: two cheeks of wood, two wheels with spokes
          shapes.beam(part(mat.wood), on(0.7, 1.22 * way, -0.45), on(-2.7, 1.0 * way, -1.2), 0.26, 0.66, 3)
          local hub, rim = on(0, 1.72 * way, -0.55), {}
          for k = 0, 16 do
            local a = 2 * pi * k / 16
            rim[k + 1] = on(0.98 * cos(a), 1.72 * way, -0.55 + 0.98 * sin(a))
          end
          tube(part(mat.wood), rim, 0.17, 6, f.nx, f.ny, true)
          for k = 0, 4 do
            local a = pi * k / 5
            shapes.beam(part(mat.wood), on(0.9 * cos(a), 1.72 * way, -0.55 + 0.9 * sin(a)), on(-0.9 * cos(a), 1.72 * way, -0.55 - 0.9 * sin(a)), 0.13, 0.13, 0)
          end
          capsule(mat.iron, { hub[1] - f.nx * 0.24, hub[2] - f.ny * 0.24, hub[3] }, { hub[1] + f.nx * 0.24, hub[2] + f.ny * 0.24, hub[3] }, 0.26, f.tx, f.ty, 10)
        end
        capsule(mat.iron, on(0, -1.7, -0.55), on(0, 1.7, -0.55), 0.13, f.tx, f.ty, 6)
        shapes.beam(part(mat.wood), on(-2.3, -0.95, -1.12), on(-2.3, 0.95, -1.12), 0.4, 0.24, 3)
      end, ball = function(radius) ball(c, radius) end, fire = function() -- a star of fire at the mouth, seen for a moment
        for k = 0, 6 do
          local a = 2 * pi * k / 7
          local far_, up, off = k % 2 == 0 and 2.6 or 1.7, sin(a), cos(a)
          tube(part(mat.lava), { on(MOUTH - 0.4, 0.4 * off, 0.2 + 0.4 * up), on(MOUTH + 0.5, 0.75 * off, 0.24 + 0.75 * up), on(MOUTH + far_, 1.35 * off, 0.3 + 1.35 * up) }, { 0.3, 0.55, 0.02 }, 6, f.nx, f.ny)
        end
        tube(part(mat.lava), { on(MOUTH - 0.5, 0, 0.2), on(MOUTH + 0.9, 0, 0.26), on(MOUTH + 4.2, 0, 0.5) }, { 0.5, 0.95, 0.02 }, 8, f.nx, f.ny)
      end })
  end

  local stop = p.ends and long - 9 or long - 4
  for side = -1, 1, 2 do
    local k, last = 0, nil
    for d = 0.3, stop - LONG, LONG + GAP do
      if floor(d / 60) ~= last then
        last = floor(d / 60)
        local f, z = here(d, 0)
        shapes.from({ f.x, f.y, z })
      end
      barrier(d, side, k % 2 == 0)
      k = k + 1
      shapes.emit()
    end
  end
  -- Stones on the slopes below them
  for side = -1, 1, 2 do
    local d, last = rand(2, 9), nil
    while d < stop do
      if floor(d / 60) ~= last then
        last = floor(d / 60)
        local f, z = here(d, 0)
        shapes.from({ f.x, f.y, z })
      end
      if p.solid(d) then
        local g = at(p, first + d)
        local q = (M.half(d) + rand(0.4, 1.8)) * side
        local h = surface(d, M.half(d) * side) - (abs(q) - M.half(d)) * 1.5
        stone(part(mat.rock), g, q, 0, h - 0.1, rand(0.35, 0.8), rand)
      end
      d = d + rand(9, 16)
      shapes.emit()
    end
  end
  for i = 0, floor((stop - p.plain) / PART) do
    local kind, from = KINDS[i % #KINDS + 1], p.plain + i * PART
    if kind == 'cannons' and from + PART < stop then
      local f, z = here(from)
      shapes.from({ f.x, f.y, z })
      cannon(from + 30, 1)
      cannon(from + 38, -1)
    end
    shapes.emit()
  end
  shapes.emit(true)
end

-- The finish: the car has come down to the ground and is past the last metre of the way. Says FINISH once, until M.reset()
local finished = false
function M.reset() finished = false end

-- p: the plan of the jump, car: the player's car. Returns true the first time it is so
function M.finish(p, car)
  if finished or not p or not p.ends or not car then return false end
  local pos = car:getPosition()
  local s = (pos.x - p.x) * p.tx + (pos.y - p.y) * p.ty
  local d = s - p.first
  if d < p.long - 1.5 or d > p.long + 30 then return false end
  if pos.z - p.surface(min(d, p.long), 0) > 4 then return false end -- still in the air
  finished = true
  guihooks.trigger('EndlessRoadsFinish', { text = 'FINISH' })
  return true
end

return M
