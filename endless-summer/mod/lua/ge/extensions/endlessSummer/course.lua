-- Endless Summer: the wrecked ridge the car comes down on after the big jump, and that leads down to the bottom.
--
-- shape() turns a line along the way into a surface: some smooth metres where the car lands, then one part after the other with waves,
-- broken slabs, trenches full of lava, saw blades, stones, mud holes, logs, ledges, humps and ruts, harder and harder. build() makes it:
-- burnt rock on tall piers, with cracks that glow, steel ramps, gantries, barriers and fires. The land below it is made by burnt.lua.

local abs, ceil, cos, exp, floor, max, min, pi, sin, sqrt = math.abs, math.ceil, math.cos, math.exp, math.floor, math.max, math.min, math.pi, math.sin, math.sqrt

local M = {}

local PLAIN = 44           -- metres where the car comes down
local PART = 34            -- metres of each kind of ground
local NARROW, WIDE = 9, 18 -- half the width where the car lands and further on
local DIG = 2.2            -- metres the ground lies above the line, so the holes do not reach what is below it
local TRENCH = 2.7         -- metres, how deep one is
local POOL = 1             -- metres of lava in it
local ROW, COLUMNS = 1.25, 24
local SOLID = 10           -- metres above the ground up to which it is a hill, some more or less so it does not change too often. Higher up it stands on piers
local THICK = 3            -- metres, there
local BANK = 2.8           -- metres of its sides that go up
local KINDS = { 'waves', 'slabs', 'gap', 'saws', 'stones', 'mud', 'gap', 'logs', 'ledges', 'saws', 'slant', 'ruts' }
M.WIDE = WIDE
M.LEAST = PLAIN + 10 * PART + 8 -- metres for the first ten

-- Which kind of ground lies over which
local OVER = { dirt = 1, rock = 2, mud = 3, crust = 4 }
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

-- line(d): the height of the way down, `d` metres behind its start. long: metres of it. ends: it comes to the ground there, so it gets level across.
-- Returns surface(d, q), the height q metres to the left of the middle, kind(d, q), what it is made of: 'dirt', 'mud', 'rock' or 'crust',
-- pool(d), the height of the lava in a trench there or nil, and the trenches: { from, to, level, wide }, wide for the second one, which is harder
function M.shape(line, long, ends)
  local function part(d) -- which kind, how far into it, how much of it
    local i = floor((d - PLAIN) / PART)
    if i < 0 then return nil, 0, 0 end
    local t = (d - PLAIN) / PART - i
    return KINDS[i % #KINDS + 1], t, smooth(t / 0.16) * smooth((1 - t) / 0.16) * smooth((long - 8 - d) / 12) * (0.9 + 0.4 * min(1, d / 260)), i
  end
  local gaps = {}
  for i = 0, floor((long - PLAIN) / PART) - 1 do
    local from = PLAIN + i * PART
    if KINDS[i % #KINDS + 1] == 'gap' and from + PART + 12 < long then
      local wide = i % #KINDS > 4
      local a = from + 17
      local b = a + (wide and 7 or 5.2)
      gaps[#gaps + 1] = { a, b, line((a + b) / 2) + DIG - TRENCH + POOL, wide }
    end
  end
  local function trench(d) -- how much of one there is, 0 to 1, and how much higher the ground in front of it
    for _, g in ipairs(gaps) do
      if d > g[1] - 9 and d < g[2] + 0.1 then
        return smooth((d - g[1]) / 0.6) * smooth((g[2] - d) / 0.6), 1.05 * max(0, min(1, (d - g[1] + 9) / 9)) ^ 2, g
      end
    end
    return 0, 0
  end
  local function hole(d, q, t, i) -- how deep in one of the three mud holes of this part, 0 to 1
    local side = i % 2 == 0 and 1 or -1
    local far = min(((t - 0.3) * PART / 7) ^ 2 + ((q - 4 * side) / 8) ^ 2, ((t - 0.72) * PART / 6) ^ 2 + ((q + 5 * side) / 8) ^ 2, ((t - 0.4) * PART / 6) ^ 2 + ((q + 11 * side) / 5) ^ 2)
    return smooth((1 - sqrt(far)) * 1.8)
  end
  local function surface(d, q)
    local tail = ends and smooth((long - d) / 9) or 1
    local rough = smooth((d - PLAIN + 4) / 12) * tail
    local z = line(d) + DIG * rough
    z = z + (0.10 * sin(d * 0.83 + q * 0.71) + 0.08 * sin(d * 1.61 - q * 1.27 + 1) + 0.07 * sin(q * 2.1 + d * 0.37 + 2)) * (0.3 + 0.7 * rough) * tail * min(1, d / 6)
    local kind, t, much, i = part(d)
    if kind == 'waves' then z = z + 0.58 * much * sin(d * 2 * pi / 7.5 + 0.12 * q)
    elseif kind == 'stones' then z = z + 0.2 * much * sin(d * 1.1 + 2 * sin(q * 0.8)) * sin(q * 1.2 + 1)
    elseif kind == 'slant' then z = z + 0.75 * much * sin(d * 2 * pi / 10) * max(-1, min(1, q / 3.5))
    elseif kind == 'mud' then z = z - 0.9 * much * hole(d, q, t, i)
    elseif kind == 'slabs' then z = z + 0.25 * much * sin(d * 0.9 + 1.3 * sin(q * 0.5))
    elseif kind == 'ledges' then z = z + 0.9 * much * ((d - PLAIN + 0.9 * sin(q * 0.5)) / 7.5 % 1 - 0.5)
    elseif kind == 'ruts' then
      for side = -1, 1, 2 do z = z - 0.7 * much * exp(-((q - side * 2.1 - 1.6 * sin(d * 0.21 + side)) / 0.85) ^ 2) end
    end
    local bank = smooth((abs(q) - M.half(d) + BANK) / BANK) * tail
    if bank > 0 then -- in places it is broken off
      local side = q > 0 and 1 or -1
      local left = 1 - rough * smooth(1.6 * sin(d * 0.115 + 2 * side) + 0.7 * sin(d * 0.31 + side) - 0.3)
      z = z + bank * left * (1.3 + 0.5 * rough + (0.25 * sin(d * 0.9 + q) + 0.2 * sin(d * 0.37 + 2)) * min(1, d / 6))
    end
    local deep, before = trench(d)
    if deep > 0 then z = z * (1 - deep) + (line(d) + DIG - TRENCH + 0.1 * sin(q * 1.7 + d)) * deep end
    return z + before * (1 - deep)
  end
  local function kind(d, q)
    local what, t, much, i = part(d)
    for _, g in ipairs(gaps) do if d > g[1] - 0.01 and d < g[2] + 0.01 then return 'crust' end end
    if what == 'mud' and much > 0.4 and hole(d, q, t, i) > 0.35 then return 'mud' end
    if abs(q) > M.half(d) - 4 + 1.1 * sin(d * 0.5 + q) then return 'crust' end
    if d > PLAIN - 8 and sin(d * 0.31 + q * 0.47) + sin(d * 0.17 - q * 0.83 + 2) + 0.4 * sin(d * 0.9 + q * 1.3) > 0.92 then return 'crust' end
    return what == 'ledges' and much > 0.4 and 'rock' or 'dirt'
  end
  local function pool(d)
    local deep, _, g = trench(d)
    return deep > 0.5 and g[3] or nil
  end
  return surface, kind, pool, gaps
end

-- p: the jump, with first (metres from the car to where this begins), long (metres of it) and what shape() gives.
-- at(p, s): the frame there. ground(x, y, z): height of what is below z. shapes.pace(): lets the game draw when the time is up.
-- mat: { dirt, mud, rock, crust, log, concrete, rust, lava, iron, white, red }, the names of the materials. alive: see alive.lua.
-- Leaves behind p.solid(d): whether it is a hill there, and p.gantries: { d, height of the beam }
function M.build(shapes, p, at, ground, mat, alive)
  local quad, point, box, beam, part, stone, tube, bar = shapes.quad, shapes.point, shapes.box, shapes.beam, shapes.part, shapes.stone, shapes.tube, shapes.bar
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
  local function begin(d) -- the corners are kept as metres from there
    local f, z = here(d)
    shapes.from({ f.x, f.y, z })
  end
  local function inTrench(d, room)
    for _, g in ipairs(p.gaps) do if d > g[1] - room and d < g[2] + room then return true end end
  end

  -- where its rows are: evenly, but for the walls of a trench, which are steep
  local places = {}
  for i = 0, ceil(long / ROW) do places[#places + 1] = min(long, i * ROW) end
  for _, g in ipairs(p.gaps) do
    local keep, edges = {}, { g[1], g[1] + 0.6, g[2] - 0.6, g[2] }
    for _, d in ipairs(places) do
      local near = false
      for _, e in ipairs(edges) do near = near or abs(d - e) < 0.5 end
      if not near then keep[#keep + 1] = d end
    end
    for _, e in ipairs(edges) do keep[#keep + 1] = e end
    table.sort(keep)
    places = keep
  end

  local rows, n = {}, #places - 1
  for i = 0, n do
    local d = places[i + 1]
    local f, w = at(p, first + d), M.half(d)
    local row = { f = f, d = d, w = w, kinds = {} }
    for k = 0, COLUMNS do
      local q = w * (2 * k / COLUMNS - 1)
      local z = surface(d, q)
      local e = 0.6
      local d0, d1 = max(0, d - e), min(long, d + e)
      for _, g in ipairs(p.gaps) do -- the edge of a trench is sharp
        if d == g[1] then d1 = d elseif d == g[2] then d0 = d end
      end
      local along, across = (surface(d1, q) - surface(d0, q)) / (d1 - d0), (surface(d, q + e) - surface(d, q - e)) / (2 * e)
      local l = sqrt(1 + along * along + across * across)
      local c = point(f, q, 0, z)
      row.kinds[k] = p.kind(d, q)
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
    quad(part(mat.crust), p1, p2, p3, p4, { d0 / TILE, p1[3] / TILE }, { d1 / TILE, p2[3] / TILE }, { d1 / TILE, p3[3] / TILE }, { d0 / TILE, p4[3] / TILE }, ox, oy, oz)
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
        quad(part(mat.crust), a, b, c, d, { u0, a[3] / TILE }, { u1, b[3] / TILE }, { u1, c[3] / TILE }, { u0, d[3] / TILE }, a[1] + b[1] - 2 * row.f.x, a[2] + b[2] - 2 * row.f.y, 0)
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
    local lava = p.pool((a.d + b.d) / 2)
    for side = -1, 1, 2 do
      local a1, a2, a3 = skirt(a, side)
      local b1, b2, b3 = skirt(b, side)
      local ox, oy = a.f.nx * side, a.f.ny * side
      wall(a2, b2, b1, a1, a.d, b.d, ox, oy, 0.05)
      wall(a3, b3, b2, a2, a.d, b.d, ox, oy, a.solid and 0.05 or -0.4)
      if lava and a.solid and b.solid then -- it runs over, and down the side
        local function out(c) return { c[1] + ox * 0.3, c[2] + oy * 0.3, c[3] + 0.1 } end
        local a0, b0 = point(a.f, (a.w + 0.3) * side, 0, lava), point(b.f, (b.w + 0.3) * side, 0, lava)
        for _, c in ipairs({ { a0, b0, out(b2), out(a2) }, { out(a2), out(b2), out(b3), out(a3) } }) do
          quad(part(mat.lava), c[1], c[2], c[3], c[4], { a.d / 16, c[1][3] / 16 }, { b.d / 16, c[2][3] / 16 }, { b.d / 16, c[3][3] / 16 }, { a.d / 16, c[4][3] / 16 }, ox, oy, 0.2)
        end
      elseif lava then
        local g = max(a.low, a.base - 120) - 1
        for _, way in ipairs({ 1, -1 }) do -- a fall, seen from both sides
          local off = (a.w + 0.35 + 0.05 * way) * side
          quad(part(mat.lava), point(a.f, off, 0, lava), point(b.f, off, 0, lava), point(b.f, off, 0, g), point(a.f, off, 0, g), { a.d / 16, lava / 16 }, { b.d / 16, lava / 16 }, { b.d / 16, g / 16 }, { a.d / 16, g / 16 }, ox * way, oy * way, 0)
        end
      end
    end
    if lava then
      for k = 1, 6 do
        local q0, q1 = (a.w + 0.32) * (1 - (k - 1) / 3), (a.w + 0.32) * (1 - k / 3)
        quad(part(mat.lava), point(a.f, q0, 0, lava), point(a.f, q1, 0, lava), point(b.f, q1, 0, lava), point(b.f, q0, 0, lava), { q0 / 16, a.d / 16 }, { q1 / 16, a.d / 16 }, { q1 / 16, b.d / 16 }, { q0 / 16, b.d / 16 }, 0, 0, 1)
      end
    end
    if not (a.solid and b.solid) then
      local _, _, l0 = skirt(a, 1)
      local _, _, r0 = skirt(a, -1)
      local _, _, l1 = skirt(b, 1)
      local _, _, r1 = skirt(b, -1)
      quad(part(mat.crust), l0, r0, r1, l1, { a.w / TILE, a.d / TILE }, { -a.w / TILE, a.d / TILE }, { -b.w / TILE, b.d / TILE }, { b.w / TILE, b.d / TILE }, 0, 0, -1)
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

  -- What lies on it --------------------------------------------------------------------------

  local function lump(d, q, r, kind)
    local f, z = here(d, q)
    stone(part(mat[kind or 'rock']), f, q, 0, z, r, rand)
  end
  -- A plate or a slab: its corners, each `up` metres above the ground there, `thick` metres of it
  local function plate(material, d0, d1, q0, q1, up, thick)
    local low, high = {}, {}
    for i, c in ipairs({ { d0, q0 }, { d0, q1 }, { d1, q1 }, { d1, q0 } }) do
      local f, z = here(c[1], c[2])
      high[i] = point(f, c[2], 0, z + up[i])
      low[i] = point(f, c[2], 0, z + up[i] - thick)
    end
    shapes.hull(part(material), low, high, 3)
  end
  local function chain(a_, b_, sag)
    local points = {}
    for i = 0, 6 do
      local t = i / 6
      points[i + 1] = { a_[1] + (b_[1] - a_[1]) * t, a_[2] + (b_[2] - a_[2]) * t, a_[3] + (b_[3] - a_[3]) * t - sag * 4 * t * (1 - t) }
    end
    local dx, dy = b_[1] - a_[1], b_[2] - a_[2]
    local l = sqrt(dx * dx + dy * dy)
    tube(part(mat.iron), points, 0.06, 4, l > 0.01 and -dy / l or 1, l > 0.01 and dx / l or 0)
  end
  local function barrier(d, q, turn) -- of concrete, 3 m long. turn: metres its far end stands further in
    local f, z = here(d, q)
    local g, y = here(d + 3, q + turn)
    local w = 0.3
    bar(part(mat.concrete), point(f, q, 0, z - 0.08), point(g, q + turn, 0, y - 0.08), { { -w, 0 }, { -w, 0.1 }, { -0.16, 0.36 }, { -0.1, 0.95 }, { 0.1, 0.95 }, { 0.16, 0.36 }, { w, 0.1 }, { w, 0 } })
  end
  local function railing(d, q) -- bent, 7 m
    local last
    for i = 0, 3 do
      local f, z = here(d + i * 2.3, q)
      local lean, sink = rand(-0.5, 0.5), rand(0, 0.45)
      local foot, head = point(f, q, 0, z - 0.4), point(f, q + lean, 0, z + 1.05 - sink)
      beam(part(mat.rust), foot, head, 0.1, 0.1, 2)
      if last then
        beam(part(mat.rust), last, head, 0.07, 0.1, 0)
        local function half(a_, b_) return { (a_[1] + b_[1]) / 2, (a_[2] + b_[2]) / 2, (a_[3] + b_[3]) / 2 + 0.15 } end
        beam(part(mat.rust), half(last, point(at(p, first + d + (i - 1) * 2.3), q, 0, last[3] - 1)), half(head, foot), 0.06, 0.08, 0)
      end
      last = head
    end
  end
  -- A beam of steel lattice from one point to another, `w` metres thick, not upright unless `up` is given: { x, y }, level and across it
  local function lattice(a_, b_, w, step, up)
    local dx, dy, dz = b_[1] - a_[1], b_[2] - a_[2], b_[3] - a_[3]
    local l = sqrt(dx * dx + dy * dy + dz * dz)
    local tx, ty, tz = dx / l, dy / l, dz / l
    local flat = sqrt(tx * tx + ty * ty)
    local sx, sy = up and up[1] or -ty / flat, up and up[2] or tx / flat
    local ux, uy, uz = ty * 0 - tz * sy, tz * sx - tx * 0, tx * sy - ty * sx
    local function corner(t, i)
      local s, u = (i == 1 or i == 4) and -w / 2 or w / 2, i < 3 and -w / 2 or w / 2
      return { a_[1] + tx * t + sx * s + ux * u, a_[2] + ty * t + sy * s + uy * u, a_[3] + tz * t + uz * u }
    end
    local steel = part(mat.rust)
    for i = 1, 4 do beam(steel, corner(0, i), corner(l, i), 0.16, 0.16, 3) end
    local many = max(1, floor(l / step + 0.5))
    for k = 1, many do
      for i = 1, 4 do
        local t0, t1 = l * (k - 1) / many, l * k / many
        if (k + i) % 2 == 0 then t0, t1 = t1, t0 end
        beam(steel, corner(t0, i), corner(t1, i % 4 + 1), 0.08, 0.08, 0)
      end
    end
  end
  p.gantries = {}
  local function gantry(d, broken)
    local f, w, high = at(p, first + d), M.half(d) - 0.9, 8.2
    local feet, side = {}, { f.nx, f.ny }
    for way = -1, 1, 2 do
      local z = surface(d, w * way)
      feet[way] = z
      box(part(mat.concrete), f, w * way, 0, z - 1.5, z + 0.5, 2, 2, 2)
    end
    local up = max(feet[-1], feet[1]) + high
    lattice(point(f, w, 0, feet[1] + 0.4), point(f, w, 0, up), 1, 1.7, side)
    if broken then -- one side has come down
      lattice(point(f, -w, 0, feet[-1] + 0.4), point(f, -w - 0.8, -1.4, feet[-1] + 3.6), 1, 1.7, side)
      lattice(point(f, w + 1, 0, up + 0.5), point(f, -w + 1.5, -1.2, feet[-1] + 1.3), 0.9, 1.9)
      return
    end
    lattice(point(f, -w, 0, feet[-1] + 0.4), point(f, -w, 0, up), 1, 1.7, side)
    lattice(point(f, w + 1, 0, up + 0.5), point(f, -w - 1, 0, up + 0.5), 1, 1.9)
    p.gantries[#p.gantries + 1] = { d, up }
    chain(point(f, w - 1, 0, up), point(f, w - 8, 0, up), 2.2)
    chain(point(f, -w + 1, 0, up), point(f, -w + 7, 0, up), 1.6)
    chain(point(f, w - 5, 0.3, up), point(f, w - 5, 0.35, up - 3.6), 0)
  end
  local function ramp(d, q, wide, l, high) -- a loose one of steel
    plate(mat.rust, d, d + l, q - wide / 2, q + wide / 2, { 0.03, 0.03, high, high }, 0.12)
    for way = -1, 1, 2 do
      local f, z = here(d + l - 0.3, q + way * (wide / 2 - 0.2))
      beam(part(mat.rust), point(f, q + way * (wide / 2 - 0.2), 0, z - 0.3), point(f, q + way * (wide / 2 - 0.2), 0, z + high - 0.1), 0.14, 0.14, 0)
    end
  end
  local function fire(d, q, high, smoke)
    local f, z = here(d, q)
    alive.fire(point(f, q, 0, z), high, smoke)
  end

  local stop = p.ends and long - 14 or long - 6
  local d = 0
  while d < stop do -- the banks
    begin(d)
    local till = min(stop, d + 60)
    while d < till do
      for side = -1, 1, 2 do
        local d_ = d + rand(0, 3)
        lump(d_, (M.half(d) - rand(0.1, 0.9)) * side, rand(0.45, d > PLAIN and 1.35 or 0.7), rand(0, 1) < 0.6 and 'crust' or 'rock')
        local what, q = rand(0, 1), (M.half(d) - BANK - 0.2) * side
        if d > 12 and d < stop - 8 and not inTrench(d, 9) then
          if what < 0.3 then barrier(d, q, rand(-0.7, 0.4) * side)
          elseif what < 0.44 then railing(d, q - 0.3 * side) end
        end
      end
      d = d + rand(4, 7)
      shapes.emit()
    end
  end
  for i = 0, floor((stop - PLAIN) / PART) do
    local kind, from = KINDS[i % #KINDS + 1], PLAIN + i * PART
    local harder = 0.9 + 0.4 * min(1, from / 260)
    local whole = from + PART < stop
    begin(from)
    if i % 2 == 0 and whole then gantry(from + 0.5, i % 4 == 2) end
    if kind == 'waves' and whole then
      ramp(from + 9, 6, 3.4, 5, 0.9)
      ramp(from + 21, -7.5, 3.4, 5, 1.1)
    elseif kind == 'slabs' and whole then -- a road of concrete that has burst
      for row = 0, 5 do
        for k = -2, 2 do
          if rand(0, 1) < 0.86 then
            local d_, q = from + 3 + row * 4.9 + rand(-0.3, 0.3), k * 5.3 + rand(-0.4, 0.4)
            local tip, lean = rand(-0.22, 0.26) * harder, rand(-0.24, 0.24) * harder
            plate(mat.concrete, d_, d_ + 4.3, q - 2.4, q + 2.4, { 0.32 - tip - lean, 0.32 - tip + lean, 0.32 + tip + lean, 0.32 + tip - lean }, 0.75)
            if rand(0, 1) < 0.4 then -- the steel in it
              for j = -1, 1 do
                local f, z = here(d_, q + j * 1.3)
                beam(part(mat.rust), point(f, q + j * 1.3, 0.2, z + 0.12), point(f, q + j * 1.3 + rand(-0.3, 0.3), -0.7, z + rand(0.2, 0.7)), 0.05, 0.05, 0)
              end
            end
          end
        end
      end
    elseif kind == 'gap' then
      for _, g in ipairs(p.gaps) do
        if g[1] > from and g[1] < from + PART then
          for _, q in ipairs(g[4] and { -5 } or { 6, -8 }) do -- narrow bridges of steel
            local low, high, f0, f1 = {}, {}, at(p, first + g[1] - 0.3), at(p, first + g[2] + 1.4)
            for k, c in ipairs({ { f0, -1.35, g[1] }, { f0, 1.35, g[1] }, { f1, 1.35, g[2] + 1.4 }, { f1, -1.35, g[2] + 1.4 } }) do
              local z = surface(c[3], q + c[2]) + 0.07
              high[k], low[k] = point(c[1], q + c[2], 0, z), point(c[1], q + c[2], 0, z - 0.14)
            end
            shapes.hull(part(mat.rust), low, high, 3)
            for way = 1, 2 do beam(part(mat.rust), low[way], low[way == 1 and 4 or 3], 0.2, 0.3, 3) end
          end
          for side = -1, 1, 2 do fire(g[1] - 2.5, 13.5 * side, rand(2.4, 3.2), side == 1) end
        end
      end
    elseif kind == 'saws' and whole then
      for row = 0, 2 do
        local d_, free = from + 7 + row * 10, ({ 1, 4, 2 })[row + 1]
        if i % 4 == 1 then free = 6 - free end
        for k = 1, 5 do
          local q = (k - 3) * 6.4 + rand(-0.6, 0.6)
          if k ~= free and rand(0, 1) < 0.86 then
            local r, turn = rand(2.2, 2.9), rand(-0.6, 0.6)
            local f, z = here(d_, q)
            local ax, ay = f.tx * cos(turn) + f.nx * sin(turn), f.ty * cos(turn) + f.ny * sin(turn)
            local c = point(f, q, 0, z + 0.32 * r)
            alive.blade(c, ax, ay, r, rand(1.2, 1.9) * (rand(0, 1) < 0.5 and 1 or -1))
            box(part(mat.rust), { x = c[1], y = c[2], tx = ax, ty = ay, nx = -ay, ny = ax }, 0, 0, z - 0.7, z + 0.3, 2.1 * r, 0.7, 2)
          end
        end
      end
    elseif kind == 'stones' then
      for row = 0, 7 do -- in rows with a gap that wanders from side to side
        local d_ = from + 4 + row * 3.6
        local free = 9 * sin(row * 1.1 + i)
        for q = -14, 14, 2.05 do
          local q_ = q + rand(-0.5, 0.5)
          if abs(q_ - free) > 1.6 and rand(0, 1) < 0.62 and d_ < stop then lump(d_ + rand(-1.2, 1.2), q_, rand(0.34, 0.68) * harder, rand(0, 1) < 0.3 and 'crust') end
        end
      end
      for side = -1, 1, 2 do if from + 26 < stop then lump(from + (side == 1 and 12 or 24), 9.4 * side, rand(1.5, 2), 'crust') end end
    elseif kind == 'logs' then
      for l = 0, 3 do
        local d_, r = from + 6.5 + l * 7, rand(0.24, 0.3) * harder
        if d_ < stop then
          for half = -1, 1, 2 do
            local f, lean = at(p, first + d_), rand(-1.4, 1.4)
            local q0, q1 = half * rand(0.4, 1), half * rand(11, 14)
            local z = max(surface(d_, q0), surface(d_, (q0 + q1) / 2), surface(d_, q1)) + r * 0.35
            tube(part(mat.log), { point(f, q0, -lean / 2, z), point(f, (q0 + q1) / 2, 0, z), point(f, q1, lean, z) }, { r, r * 1.08, r * 0.95 }, 9, f.tx, f.ty, true)
            lump(d_ + lean, q1, 0.7) -- it holds it
          end
        end
      end
    elseif whole then -- some loose ones
      for _ = 1, 9 do lump(from + rand(3, PART - 3), rand(-13, 13), rand(0.2, 0.36)) end
      ramp(from + rand(8, 22), rand(-9, 9), 3.2, 4.6, rand(0.7, 1.1))
    end
    if kind ~= 'gap' and whole then
      local side = i % 2 == 0 and 1 or -1
      fire(from + rand(6, 28), (M.WIDE - rand(1.5, 3)) * side, rand(1.8, 3), i % 3 == 0)
    end
    shapes.emit()
  end
  shapes.emit(true)
end

return M
