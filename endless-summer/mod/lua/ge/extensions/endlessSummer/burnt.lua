-- Endless Summer: the burnt land below the jump, a lake of lava with islands of rock in it and a shore of cinders round it.
--
-- Two sheets over the map's own ground: the lava, level with it, and the rock, which goes up and down through the lava. So the shore
-- comes out by itself. The rim goes under the ground, and beyond it the map is as it was.

local abs, ceil, floor, max, min, sin, sqrt = math.abs, math.ceil, math.floor, math.max, math.min, math.sin, math.sqrt

local M = {}

local SIDE = 66       -- metres to both sides of the way
local STEP = 4.4      -- metres between two corners
local LAVA = 0.45     -- metres of lava above the ground
local STEEP = 7       -- metres of height within one step: that is a cliff of the map, and stays as it is
local ROCK, FLOW = 9, 16 -- metres of one picture
M.SIDE = SIDE

local function smooth(t)
  t = max(0, min(1, t))
  return t * t * (3 - 2 * t)
end

local function noise(s, q) -- -1 to 1
  return (sin(s * 0.113 + 1.7 * sin(q * 0.061)) + sin(q * 0.147 + 1.3 * sin(s * 0.083 + 1)) + 0.7 * sin(s * 0.29 - q * 0.23) + 0.5 * sin(s * 0.41 + q * 0.53 + 2)) / 3.2
end

-- p: the jump. from, to: metres along the way. ground(x, y, z): the height below z. at(p, s): the frame there. mat: see course.lua. alive: see alive.lua
-- Returns the function lava(s, q): the height of the lava there, or nil
function M.build(shapes, p, from, to, ground, sea, at, mat, alive)
  local quad, part = shapes.quad, shapes.part
  local n, m = ceil((to - from) / STEP), ceil(2 * SIDE / STEP)
  local grid, level = {}, {}
  for i = 0, n do
    grid[i], level[i] = {}, {}
    local s = from + (to - from) * i / n
    local top = s < p.first and p.rails - 1 or p.surface(min(p.long, s - p.first), 0) + 12
    for k = 0, m do
      local q = -SIDE + 2 * SIDE * k / m
      local x, y = p.x + p.tx * s - p.ty * q, p.y + p.ty * s + p.tx * q
      local h = sea or -1000
      for _, o in ipairs({ { 0, 0 }, { 1.6, 1.6 }, { -1.6, 1.6 }, { 1.6, -1.6 }, { -1.6, -1.6 } }) do h = max(h, ground(x + o[1], y + o[2], top)) end
      local wave = noise(s, q)
      local far = max(abs(q) / SIDE, 1 - (s - from) / 4, 1 - (to - s) / 40) + 0.09 * sin(s * 0.13 + q * 0.05) + 0.05 * sin(s * 0.37 - q * 0.2) + 0.06 * wave
      local lake, out = smooth((0.8 - far) / 0.12), smooth((far - 0.86) / 0.1)
      local isle = -1.1 + 3.4 * smooth((wave - 0.08) / 0.5) -- in the lake
      local shore = 0.9 + 0.7 * wave
      local rock = (lake * isle + (1 - lake) * shore) * (1 - out) - 0.8 * out
      grid[i][k] = { x = x, y = y, h = h, z = h + rock, lava = h + LAVA, wet = lake > 0.02, over = out < 0.98 }
      level[i][k] = h > -900 and lake > 0.5 and rock < LAVA and h + LAVA or nil
    end
    shapes.pace()
  end

  local function normal(i, k)
    local a, b, c, d = grid[max(0, i - 1)][k], grid[min(n, i + 1)][k], grid[i][max(0, k - 1)], grid[i][min(m, k + 1)]
    local ds, dq = sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2), sqrt((d.x - c.x) ^ 2 + (d.y - c.y) ^ 2)
    local along, across = (b.z - a.z) / ds, (d.z - c.z) / dq
    local l = sqrt(1 + along * along + across * across)
    return { -(p.tx * along - p.ty * across) / l, -(p.ty * along + p.tx * across) / l, 1 / l }
  end
  for i = 1, n do
    local s = from + (to - from) * (i - 0.5) / n
    if i % 24 == 1 then
      local f = at(p, s)
      shapes.from({ f.x, f.y, grid[i][floor(m / 2)].h > -900 and grid[i][floor(m / 2)].h or p.rails })
    end
    local d = s - p.first
    local hidden = d > 3 and d < p.long - 3 and p.solid(d) and p.solid(min(p.long, d + 4)) and 11 or 0 -- below the hill nobody sees it
    for k = 1, m do
      local a, b, c, e = grid[i - 1][k - 1], grid[i - 1][k], grid[i][k], grid[i][k - 1]
      local lo, hi = min(a.h, b.h, c.h, e.h), max(a.h, b.h, c.h, e.h)
      local q0, q1 = -SIDE + 2 * SIDE * (k - 1) / m, -SIDE + 2 * SIDE * k / m
      if hi - lo < STEEP and lo > -900 and max(abs(q0), abs(q1)) > hidden then
        local function uv(o, tile) return { o.x / tile, o.y / tile } end
        if a.wet or b.wet or c.wet or e.wet then
          quad(part(mat.lava), { a.x, a.y, a.lava }, { b.x, b.y, b.lava }, { c.x, c.y, c.lava }, { e.x, e.y, e.lava }, uv(a, FLOW), uv(b, FLOW), uv(c, FLOW), uv(e, FLOW), 0, 0, 1)
        end
        local seen = a.z > a.lava - 0.3 or b.z > b.lava - 0.3 or c.z > c.lava - 0.3 or e.z > e.lava - 0.3
        if (a.over or b.over or c.over or e.over) and (seen or not (a.wet and b.wet and c.wet and e.wet)) then
          quad(part(mat.crust), { a.x, a.y, a.z }, { b.x, b.y, b.z }, { c.x, c.y, c.z }, { e.x, e.y, e.z }, uv(a, ROCK), uv(b, ROCK), uv(c, ROCK), uv(e, ROCK), 0, 0, 1,
            normal(i - 1, k - 1), normal(i - 1, k), normal(i, k), normal(i, k - 1))
        end
      end
    end
    shapes.emit()
  end

  -- What stands in it: rocks, large on the shore, and fires
  local seed = floor(abs(p.x * 11 + p.y * 3)) % 9973 + 1
  local function rand(a, b)
    seed = (seed * 16807) % 2147483647
    return a + (b - a) * seed / 2147483647
  end
  local fires = 0
  for i = 3, n - 6, 2 do
    local f = at(p, from + (to - from) * i / n)
    shapes.from({ f.x, f.y, grid[i][floor(m / 2)].h })
    for side = -1, 1, 2 do
      local k = floor(m / 2 + side * rand(p.solid and 7 or 5, m / 2 - 2))
      local o = grid[i][k]
      local s = from + (to - from) * i / n
      if o and o.h > -900 and max(abs(o.h - grid[i + 1][k].h), abs(o.h - grid[i][k - 1].h)) < 3 and s > p.first - 6 then
        local q = -SIDE + 2 * SIDE * k / m
        local r = rand(0.9, 2.6)
        shapes.stone(part(mat.crust), f, q, 0, max(o.z, o.h - 0.4), r, rand, 7)
        if fires < 9 and i % 14 == (side == 1 and 3 or 9) then
          fires = fires + 1
          alive.fire({ o.x + p.tx * (r + 1), o.y + p.ty * (r + 1), max(o.z, o.lava) }, rand(4.5, 7), true)
        end
      end
    end
    shapes.emit()
  end
  shapes.emit(true)

  return function(s, q)
    local i, k = floor((s - from) / (to - from) * n + 0.5), floor((q + SIDE) / (2 * SIDE) * m + 0.5)
    return level[i] and level[i][k]
  end
end

return M
