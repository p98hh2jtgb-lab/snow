-- Endless Summer: the hard ground the car comes down on after the big jump, and that leads down to the bottom.
--
-- shape() turns a line along the way into a surface: some smooth metres where the car lands, then one part after the other with
-- waves, stones, slanting humps, mud holes, logs, ledges and ruts, harder and harder. build() makes it, with banks at both sides.

local ceil, exp, floor, max, min, sin, sqrt = math.ceil, math.exp, math.floor, math.max, math.min, math.sin, math.sqrt
local pi = math.pi

local M = {}

local PLAIN = 42           -- metres where the car comes down
local PART = 34            -- metres of each kind of ground
local NARROW, WIDE = 7, 12 -- half the width where the car lands and further on
local DIG = 1              -- metres the ground lies above the line, so the holes do not reach what is below it
local ROW, COLUMNS = 1.25, 16
local SOLID = 10           -- metres above the ground up to which it is a hill, some more or less so it does not change too often. Higher up it stands on pillars
local THICK = 2.6          -- metres, there
local KINDS = { 'waves', 'stones', 'slant', 'mud', 'logs', 'ledges', 'ruts' }
M.WIDE = WIDE

local function smooth(t)
  t = max(0, min(1, t))
  return t * t * (3 - 2 * t)
end

-- Half the width, `d` metres behind the start of the landing
function M.half(d) return NARROW + (WIDE - NARROW) * smooth((d - 28) / 24) end

-- line(d): the height of the way down, `d` metres behind its start. long: metres of it. ends: it comes to the ground there, so it gets level across
-- Returns surface(d, q), the height q metres to the left of the middle, and kind(d, q), what it is made of: 'dirt', 'mud' or 'rock'
function M.shape(line, long, ends)
  local function part(d) -- which kind, how far into it, how much of it
    local i = floor((d - PLAIN) / PART)
    if i < 0 then return nil, 0, 0 end
    local t = (d - PLAIN) / PART - i
    return KINDS[i % #KINDS + 1], t, smooth(t / 0.16) * smooth((1 - t) / 0.16) * smooth((long - 8 - d) / 12) * (0.85 + 0.4 * min(1, d / 260)), i
  end
  local function hole(d, q, t, i) -- how deep in one of the two mud holes of this part, 0 to 1
    local side = i % 2 == 0 and 1 or -1
    local far = min(((t - 0.3) * PART / 7) ^ 2 + ((q - 2.5 * side) / 6.5) ^ 2, ((t - 0.72) * PART / 6) ^ 2 + ((q + 3 * side) / 6) ^ 2)
    return smooth((1 - sqrt(far)) * 1.8)
  end
  local function surface(d, q)
    local tail = ends and smooth((long - d) / 9) or 1
    local rough = smooth((d - PLAIN + 4) / 12) * tail
    local z = line(d) + DIG * rough
    z = z + (0.09 * sin(d * 0.83 + q * 0.71) + 0.07 * sin(d * 1.61 - q * 1.27 + 1) + 0.06 * sin(q * 2.1 + d * 0.37 + 2)) * (0.3 + 0.7 * rough) * tail * min(1, d / 6)
    local kind, t, much, i = part(d)
    if kind == 'waves' then z = z + 0.5 * much * sin(d * 2 * pi / 7.5)
    elseif kind == 'stones' then z = z + 0.16 * much * sin(d * 1.1 + 2 * sin(q * 0.8)) * sin(q * 1.2 + 1)
    elseif kind == 'slant' then z = z + 0.6 * much * sin(d * 2 * pi / 10) * max(-1, min(1, q / 3.5))
    elseif kind == 'mud' then z = z - 0.8 * much * hole(d, q, t, i)
    elseif kind == 'ledges' then z = z + 0.8 * much * ((d - PLAIN + 0.9 * sin(q * 0.5)) / 7.5 % 1 - 0.5)
    elseif kind == 'ruts' then
      for side = -1, 1, 2 do z = z - 0.6 * much * exp(-((q - side * 2.1 - 1.6 * sin(d * 0.21 + side)) / 0.85) ^ 2) end
    end
    local bank = smooth((math.abs(q) - M.half(d) + 2.8) / 2.8) * tail
    if bank > 0 then z = z + bank * (1.35 + 0.45 * rough + (0.25 * sin(d * 0.9 + q) + 0.2 * sin(d * 0.37 + 2)) * min(1, d / 6)) end
    return z
  end
  local function kind(d, q)
    local what, t, much, i = part(d)
    if what == 'mud' and much > 0.4 and hole(d, q, t, i) > 0.35 then return 'mud' end
    return what == 'ledges' and much > 0.4 and 'rock' or 'dirt'
  end
  return surface, kind
end

-- p: the jump, with first (metres from the car to where this begins), long (metres of it), surface and kind.
-- at(p, s): the frame there. ground(x, y, z): height of what is below z. shapes.pace(): lets the game draw when the time is up. mat: { dirt, mud, rock, log }, the names of the materials
function M.build(shapes, p, at, ground, mat)
  local quad, point, box, part = shapes.quad, shapes.point, shapes.box, shapes.part
  local long, first, surface = p.long, p.first, p.surface
  local seed = floor(math.abs(p.x * 7 + p.y * 13)) % 9973 + 1
  local function rand(a, b) -- the same jump always has the same stones
    seed = (seed * 16807) % 2147483647
    return a + (b - a) * seed / 2147483647
  end

  local rows, n = {}, ceil(long / ROW)
  for i = 0, n do
    local d = long * i / n
    local f, w = at(p, first + d), M.half(d)
    local row = { f = f, d = d, w = w }
    for k = 0, COLUMNS do
      local q = w * (2 * k / COLUMNS - 1)
      local z = surface(d, q)
      local e = 0.6
      local along, across = (surface(min(long, d + e), q) - surface(max(0, d - e), q)) / (min(long, d + e) - max(0, d - e)), (surface(d, q + e) - surface(d, q - e)) / (2 * e)
      local l = sqrt(1 + along * along + across * across)
      local c = point(f, q, 0, z)
      row[k] = { c, { c[1] / 6, c[2] / 6 }, { -(f.tx * along + f.nx * across) / l, -(f.ty * along + f.ny * across) / l, 1 / l }, q }
    end
    -- what is below its sides
    row.under = {}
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

  local function skirt(row, side) -- the rock at one side, from the top down
    local top = row[side == 1 and COLUMNS or 0][1]
    local z, d, w = top[3], row.d, row.w
    local rugged = 0.5 * sin(d * 1.3 + side) + 0.35 * sin(d * 2.9 + 2 * side)
    if row.solid then
      local foot = min(z, row.under[side]) - 0.8
      local h = z - foot
      return top, point(row.f, (w + 0.35 * h * 0.5 + 0.4 * rugged * min(1, h / 3)) * side, 0, z - h * 0.45), point(row.f, (w + 0.35 * h) * side, 0, foot)
    end
    return top, point(row.f, (w + 0.35 + 0.4 * rugged) * side, 0, z - 2), point(row.f, (w - 1.6 + 0.5 * rugged) * side, 0, row.base - THICK - 0.6 * rugged)
  end
  local function wall(p1, p2, p3, p4, d0, d1, ox, oy, oz)
    quad(part(mat.rock), p1, p2, p3, p4, { d0 / 5, p1[3] / 5 }, { d1 / 5, p2[3] / 5 }, { d1 / 5, p3[3] / 5 }, { d0 / 5, p4[3] / 5 }, ox, oy, oz)
  end
  local function across(row, ahead, bottom) -- closes it: a face over the whole width, from the surface down
    for k = 1, COLUMNS do
      local a, b = row[k - 1], row[k]
      wall({ a[1][1], a[1][2], bottom }, { b[1][1], b[1][2], bottom }, b[1], a[1], a[4], b[4], row.f.tx * ahead, row.f.ty * ahead, 0)
    end
  end

  local pillar = 0
  for i = 1, n do
    local a, b = rows[i - 1], rows[i]
    if not shapes.origin() or i == 1 or floor(a.d / 100) ~= floor((a.d - ROW) / 100) then shapes.from({ a.f.x, a.f.y, a.base }) end
    for k = 1, COLUMNS do
      local c1, c2, c3, c4 = a[k - 1], a[k], b[k], b[k - 1]
      quad(part(mat[p.kind((a.d + b.d) / 2, (c1[4] + c3[4]) / 2)]), c1[1], c2[1], c3[1], c4[1], c1[2], c2[2], c3[2], c4[2], 0, 0, 1, c1[3], c2[3], c3[3], c4[3])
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
      quad(part(mat.rock), l0, r0, r1, l1, { a.w / 5, a.d / 5 }, { -a.w / 5, a.d / 5 }, { -b.w / 5, b.d / 5 }, { b.w / 5, b.d / 5 }, 0, 0, -1)
      if a.solid ~= b.solid then -- the hill ends here
        local row, ahead = a.solid and a or b, a.solid and 1 or -1
        local g = row.low - 0.8
        local w = row.w - 1.2
        wall(point(row.f, w, 0, g), point(row.f, -w, 0, g), point(row.f, -w, 0, row.base - 0.9), point(row.f, w, 0, row.base - 0.9), 0, 2 * w, row.f.tx * ahead, row.f.ty * ahead, 0)
      elseif a.d >= pillar and a.low > -900 then
        local wide = a.w
        box(part(mat.rock), a.f, 0, 1, a.low - 1.5, a.base - THICK - 3, wide * 0.8, 3, 0, wide * 0.7, 2.6)
        box(part(mat.rock), a.f, 0, 1, a.base - THICK - 3, a.base - THICK + 0.6, wide * 0.7, 2.6, 0, wide * 1.7, 5)
        pillar = a.d + 22
      end
    end
    shapes.emit()
  end
  local a, b = rows[0], rows[n]
  shapes.from({ a.f.x, a.f.y, a.base })
  across(a, -1, a.solid and a.low - 0.8 or a.base - THICK)
  if not p.ends then across(b, 1, b.solid and b.low - 0.8 or b.base - THICK) end

  -- What lies on it. A stone is a lump with six sides, half of it in the ground
  local function stone(d, q, r)
    local f = at(p, first + d)
    local z = surface(max(0, min(long, d)), q)
    local sides, list, turn = 6, part(mat.rock), rand(0, 6)
    local rings = { { 0.95, -0.55 }, { 1.05, 0.05 }, { 0.72, 0.52 }, { 0.2, 0.7 } }
    local at_ = {}
    for i, ring in ipairs(rings) do
      at_[i] = {}
      for k = 0, sides - 1 do
        local a_ = turn + 2 * pi * (k + 0.25 * (i % 2)) / sides
        local far = r * ring[1] * rand(0.8, 1.2)
        at_[i][k] = point(f, q + far * math.cos(a_), far * sin(a_), z + r * (ring[2] + rand(-0.08, 0.08)))
      end
    end
    local mid = point(f, q, 0, z)
    for i = 2, #rings do
      for k = 0, sides - 1 do
        local m = (k + 1) % sides
        local c1, c2, c3, c4 = at_[i - 1][k], at_[i - 1][m], at_[i][m], at_[i][k]
        local u0, u1 = (k + turn) * r / 5, (k + 1 + turn) * r / 5
        quad(list, c1, c2, c3, c4, { u0, c1[3] / 5 }, { u1, c2[3] / 5 }, { u1, c3[3] / 5 }, { u0, c4[3] / 5 },
          (c1[1] + c3[1]) / 2 - mid[1], (c1[2] + c3[2]) / 2 - mid[2], (c1[3] + c3[3]) / 2 - mid[3] + (i == #rings and r or 0))
      end
    end
    local c = at_[#rings]
    quad(list, c[0], c[1], c[2], c[3], { 0, 0 }, { 0.05, 0 }, { 0.05, 0.05 }, { 0, 0.05 }, 0, 0, 1)
    quad(list, c[0], c[3], c[4], c[5], { 0, 0 }, { 0.05, 0 }, { 0.05, 0.05 }, { 0, 0.05 }, 0, 0, 1)
  end

  local stop = p.ends and long - 14 or long - 6
  local d = 0
  while d < stop do -- the banks
    shapes.from({ at(p, first + d).x, at(p, first + d).y, surface(d, 0) })
    local till = min(stop, d + 60)
    while d < till do
      for side = -1, 1, 2 do stone(d + rand(0, 3), (M.half(d) - rand(0.1, 0.9)) * side, rand(0.45, d > PLAIN and 1.25 or 0.7)) end
      d = d + rand(4, 7)
      shapes.emit()
    end
  end
  for i = 0, floor((stop - PLAIN) / PART) do
    local kind, from = KINDS[i % #KINDS + 1], PLAIN + i * PART
    local harder = 0.85 + 0.4 * min(1, from / 260)
    shapes.from({ at(p, first + from).x, at(p, first + from).y, surface(from, 0) })
    if kind == 'stones' then
      for row = 0, 7 do -- in rows with a gap that wanders from side to side
        local d_ = from + 4 + row * 3.6
        local free = 5 * sin(row * 1.1 + i)
        for q = -8.6, 8.6, 1.9 do
          local q_ = q + rand(-0.5, 0.5)
          if math.abs(q_ - free) > 1.5 and rand(0, 1) < 0.62 and d_ < stop then stone(d_ + rand(-1.2, 1.2), q_, rand(0.32, 0.62) * harder) end
        end
      end
      for side = -1, 1, 2 do if from + 26 < stop then stone(from + (side == 1 and 12 or 24), 6.4 * side, rand(1.3, 1.7)) end end
    elseif kind == 'logs' then
      for l = 0, 3 do
        local d_, r = from + 6.5 + l * 7, rand(0.22, 0.28) * harder
        if d_ < stop then
          local f, lean = at(p, first + d_), rand(-1.6, 1.6)
          local a_, b_ = rand(7.5, 9), rand(7.5, 9)
          local z = max(surface(d_, 0), surface(d_, 4), surface(d_, -4)) + r * 0.35
          shapes.tube(part(mat.log), { point(f, a_, lean, z), point(f, 0, 0, z), point(f, -b_, -lean, z) }, { r, r * 1.08, r * 0.95 }, 9, f.tx, f.ty, true)
          for side = -1, 1, 2 do stone(d_ + lean * side, (side == 1 and a_ or b_) * side, 0.6) end -- they hold it
        end
      end
    elseif kind ~= 'waves' and from + PART < stop then -- some loose ones
      for _ = 1, 5 do stone(from + rand(3, PART - 3), rand(-8, 8), rand(0.18, 0.3)) end
    end
    shapes.emit()
  end
  shapes.emit(true)
end

return M
