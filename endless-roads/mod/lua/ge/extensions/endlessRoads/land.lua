-- Endless Roads: the five lands of the page Scene. Red rocks, snowy peaks, volcanoes, dunes or green mountains rise on both sides of a drive.
--
-- Where the car drove nothing is built, there it is the map's own ground. Beside it a net of squares lies over that ground, first just
-- below it, then higher and higher, so there is no edge to see. Near the way the squares are small, further off twice as large. What is
-- steep is rock, the rest has the picture the ground of the map gets at the same time (endlessRoads.lua), and the line between them is
-- cut through the triangles, so it does not run in steps. A land is the same each time for the same place.

local abs, atan2, ceil, cos, floor, max, min, pi, sin, sqrt = math.abs, math.atan2, math.ceil, math.cos, math.floor, math.max, math.min, math.pi, math.sin, math.sqrt

local M = {}

local G = 3             -- metres of a small square, a large one has two of them
local NEAR = 66         -- metres from the way with small squares
local FAR = 190         -- metres from the way to the end of the land
local EDGE = 13         -- metres from the way that stay as they are
local CHUNK = 96        -- metres of one mesh
local EVERY = 12        -- metres between the places the distance is measured from
local UNDER = -0.8      -- metres, how deep it begins below the ground
M.FAR = FAR

local LAND, LAVA = 'endlessRoads_land_', 'endlessRoads_jump_lava'

-- noise ---------------------------------------------------------------------------------------

local P, V = {}, {}
do
  local seed = 4711
  local function rand() seed = (seed * 16807) % 2147483647 return seed / 2147483647 end
  for i = 0, 255 do P[i], V[i] = i, 2 * rand() - 1 end
  for i = 255, 1, -1 do
    local k = floor(rand() * (i + 1))
    P[i], P[k] = P[k], P[i]
  end
  for i = 0, 256 do P[256 + i] = P[i % 256] end
end

local function noise(x, y) -- -1 to 1, one bump is 1 wide
  local i, k = floor(x), floor(y)
  local u, v = x - i, y - k
  u, v = u * u * (3 - 2 * u), v * v * (3 - 2 * v)
  i, k = i % 256, k % 256
  local a, b = P[i], P[i + 1]
  local l, r = V[P[a + k]], V[P[b + k]]
  l, r = l + (V[P[a + k + 1]] - l) * v, r + (V[P[b + k + 1]] - r) * v
  return l + (r - l) * u
end

local function smooth(t)
  if t <= 0 then return 0 elseif t >= 1 then return 1 end
  return t * t * (3 - 2 * t)
end

-- the lands -----------------------------------------------------------------------------------

-- ground, rock: metres of their pictures. wild: how far the picture of the rock is pushed about, so it is not seen to repeat. steep: from which slope on it is rock.
-- rise(x, y, e): metres above the ground of the map, `e` metres beyond the edge
local KINDS = {
  { name = 'canyon', ground = 7, rock = 14, steep = 0.95, stones = 0.03, rise = function(x, y, e) -- red walls in steps, flat above
    local v = e + 11 * noise(x / 41, y / 41) + 5 * noise(x / 13, y / 13) + 1.6 * noise(x / 5, y / 5)
    local z = 0.09 * max(0, v) + 2.6 * smooth((v + 4) / 9) + 8 * smooth((v - 6) / 4)
    z = z + 14 * smooth((v - 28 - 12 * noise(x / 57 + 9, y / 57)) / 5.5) + 19 * smooth((v - 60 - 16 * noise(x / 71, y / 71 + 5)) / 7) + 15 * smooth((v - 108 - 18 * noise(x / 83 + 3, y / 83)) / 8)
    return z + 0.45 * noise(x / 6, y / 6) + 0.9 * noise(x / 17, y / 17)
  end },
  { name = 'snow', ground = 9, rock = 21, wild = 0.32, steep = 0.95, stones = 0.012, rise = function(x, y, e) -- ridges and peaks
    local a, b, c = 1 - abs(noise(x / 88, y / 88)), 1 - abs(noise(x / 37 + 3, y / 37)), 1 - abs(noise(x / 14, y / 14 + 8))
    return smooth(e / 18) * (2.4 + 1.8 * noise(x / 19, y / 19)) + smooth(e / 100) * (10 + 74 * a * a * a + 27 * a * b * b) + smooth(e / 46) * (6 * c * c + 1.4 * noise(x / 6, y / 6))
  end },
  { name = 'volcano', ground = 7, rock = 13, wild = 0.3, steep = 0.52, stones = 0.05, rise = function(x, y, e) -- black sand and broken lava, the volcanoes come on top of it
    local r = 1 - abs(noise(x / 24, y / 24))
    return smooth(e / 16) * (1.2 + 1.3 * noise(x / 15, y / 15)) + smooth(e / 34) * (6.5 * r * r * r + 2.6 * max(0, noise(x / 7.5, y / 7.5))) + smooth(e / 110) * (15 + 15 * noise(x / 63, y / 63))
  end },
  { name = 'dunes', ground = 7, stones = 0, rise = function(x, y, e) -- long backs, a sharp crest, a steep side away from the wind
    local function dune(long, high, way, twist)
      local p = (x * cos(way) + y * sin(way)) / long + twist * noise(x / (2.1 * long), y / (2.1 * long))
      local f, tall = p - floor(p), 0.62 + 0.38 * noise(floor(p) * 7.3 + (x * sin(way) - y * cos(way)) / (2.6 * long), floor(p) * 3.1)
      return high * tall * (f < 0.7 and smooth(f / 0.7) ^ 1.15 or ((1 - f) / 0.3) ^ 1.2)
    end
    return smooth(e / 30) * dune(47, 8.5, 0.7, 0.9) + smooth(e / 80) * dune(118, 25, 0.35, 0.8) + smooth(e / 12) * 1
  end },
  { name = 'green', ground = 6, rock = 19, wild = 0.32, steep = 0.86, stones = 0.014, rise = function(x, y, e) -- meadows, crags and mountains
    local a = 0.5 + 0.5 * (0.72 * noise(x / 92, y / 92) + 0.28 * noise(x / 39, y / 39))
    local r = 1 - abs(noise(x / 71 + 4, y / 71))
    local crag = smooth((noise(x / 33 + 6, y / 33) + 0.25 * noise(x / 9, y / 9) - 0.2) / 0.13)
    return smooth(e / 15) * (1.6 + 1.2 * noise(x / 21, y / 21)) + smooth(e / 85) * (10 + 48 * a ^ 1.3 + 34 * r * r * r) + smooth((e - 6) / 22) * (8.5 * crag + 0.7 * noise(x / 8, y / 8))
  end },
}
M.COUNT = #KINDS

function M.materials(kind)
  local k = KINDS[kind]
  return { LAND .. k.name, k.rock and LAND .. k.name .. '_rock' or nil }
end

-- volcanoes -----------------------------------------------------------------------------------

local CONE, TALL, CRATER, DEEP = 88, 84, 15, 11 -- metres: radius, height, radius and depth of the crater

-- One every 180 m, now on one side, now on the other, never near the way. Its lava runs down to the way
local function conesOf(way, distance)
  local list, next_, side = {}, 70, 1
  for _, w in ipairs(way) do
    if w.s >= next_ then
      next_ = w.s + 20
      for try = 1, 2 do
        local x, y = w.x + w.nx * 116 * side, w.y + w.ny * 116 * side
        local free = distance(x, y) > 101
        for _, o in ipairs(list) do if (o.x - x) ^ 2 + (o.y - y) ^ 2 < 150 ^ 2 then free = false end end
        if free then
          list[#list + 1] = { x = x, y = y, way = atan2(w.y - y, w.x - x) }
          next_, side = w.s + 180, -side
          break
        end
        side = -side
      end
    end
  end
  return list
end

-- What the volcanoes make of a height, and how much there is of lava: above 0 there is some
local function erupt(cones, x, y, z, e)
  -- the ground is torn open beside the way: narrow, winding and only here and there
  local lava = 1 - abs(noise(x / 34 + 11, y / 34)) / 0.1 - 2.2 * smooth((0.12 - noise(x / 77, y / 77 + 21)) / 0.3) - 2 * smooth((7 - e) / 5) - 2 * smooth((e - 52) / 14)
  z = z * (1 - 0.8 * smooth((lava + 1.6) / 1.6)) - 0.7 * smooth(lava + 0.8)
  for _, o in ipairs(cones) do
    local dx, dy = x - o.x, y - o.y
    local r = sqrt(dx * dx + dy * dy)
    if r < 145 then
      local wild = r * (1 + 0.1 * noise(x / 23, y / 23)) + 1.5 * noise(x / 7, y / 7)
      local high = TALL * max(0, 1 - wild / CONE) ^ 1.35 -- steeper to the top
      local rim = TALL * (1 - CRATER / CONE) ^ 1.35
      -- the lava leaves the crater where its rim is low, and goes down winding
      local ahead, beside = dx * cos(o.way) + dy * sin(o.way), dy * cos(o.way) - dx * sin(o.way)
      beside = abs(beside + smooth((ahead - 16) / 30) * 9 * noise(ahead / 26 + o.x, 0.5))
      local stream = ahead > 0 and 1 - beside / (3.4 + 0.03 * ahead + 0.7 * noise(x / 5, y / 5)) or -1
      if r > 60 then stream = min(stream, (e - 3) / 6) end -- not up to the way
      local gorge = ahead > 0 and smooth(1 - beside / 8) * smooth((ahead - 4) / 8) * smooth((60 - ahead) / 30) or 0
      if wild < CRATER then
        local floor_ = rim - DEEP
        high = floor_ + DEEP * smooth((wild - 8) / (CRATER - 8)) * (1 - gorge)
        lava = max(lava, 1 - wild / 9.5)
      else
        high = high - gorge * max(0, high - (rim - DEEP)) -- the way out is as deep as the lake
      end
      high = high + 1.2 * noise(x / 5, y / 5) * smooth((wild - CRATER) / 10) * (1 - gorge)
      if high > 0.5 then z = max(z, high) + 0.35 * min(z, high) * smooth((wild - 40) / 30) end
      if stream > -1 then z = z - 0.9 * smooth(stream * 2) - 0.6 * smooth(stream + 1) end
      lava = max(lava, stream)
    end
  end
  return z, lava
end

-- building ------------------------------------------------------------------------------------

-- shapes: see mesh.lua. way: { { x, y, z, s, nx, ny, cut }, ... }, a place every two metres. hits: { x, y, z, tx, ty, ... }, where the car ran into something.
-- ground(x, y, z): height of the map there, -1000 where there is none, z: of the way beside it. taken(x, y): something of ours stands there.
-- smoke(c): makes some rise there. Returns { squares, tops }
function M.build(shapes, kind, way, hits, ground, taken, smoke)
  local look = KINDS[kind]
  local part, tri, stone = shapes.part, shapes.tri, shapes.stone
  local GROUND, ROCK = LAND .. look.name, look.rock and LAND .. look.name .. '_rock'
  local pace = shapes.pace

  -- the way as straight pieces, and the squares of the map round it, in the order it comes to them
  local pieces, last = {}, nil
  for i, w in ipairs(way) do
    if w.cut then last = nil end
    local stop = not way[i + 1] or way[i + 1].cut
    if not last or w.s - last.s >= EVERY or stop then
      local a = last or w
      pieces[#pieces + 1] = { a.x, a.y, w.x - a.x, w.y - a.y, max(1e-6, (w.x - a.x) ^ 2 + (w.y - a.y) ^ 2), w.z }
      last = w
    end
  end
  local function measure(list, x, y) -- metres to the way, and how high it is there
    local best, z = 1e12, 0
    for i = 1, #list do
      local p = list[i]
      local dx, dy = x - p[1], y - p[2]
      local t = (dx * p[3] + dy * p[4]) / p[5]
      if t < 0 then t = 0 elseif t > 1 then t = 1 end
      dx, dy = dx - p[3] * t, dy - p[4] * t
      local d = dx * dx + dy * dy
      if d < best then best, z = d, p[6] end
    end
    return sqrt(best), z
  end
  local chunks, seen = {}, {}
  for _, p in ipairs(pieces) do
    for i = floor((p[1] - FAR) / CHUNK), floor((p[1] + FAR) / CHUNK) do
      for k = floor((p[2] - FAR) / CHUNK), floor((p[2] + FAR) / CHUNK) do
        local key = i * 65536 + k
        if not seen[key] then
          seen[key] = true
          chunks[#chunks + 1] = { i = i, k = k }
        end
      end
    end
    pace()
  end
  local cones = look.name == 'volcano' and conesOf(way, function(x, y) return (measure(pieces, x, y)) end) or {}

  -- The corners of the squares, each worked out once. near: the pieces of the way close to where it is worked at
  local near = pieces
  local nodes = {}
  local function node(i, k)
    local key = i * 1048576 + k
    local n = nodes[key]
    if n then return n end
    local x, y = i * G, k * G
    local d, z = measure(near, x, y)
    local h = ground(x, y, z)
    n = { x = x, y = y, d = d, h = h, z = h + UNDER, lava = -1 }
    if h < -900 then n.dead = true
    elseif d > EDGE - 1 and d < FAR + 3 * G then
      local e = d - EDGE
      local add, lava = look.rise(x, y, e), -1
      if cones[1] then add, lava = erupt(cones, x, y, add, e) end
      local free = smooth((d - EDGE + 1) / 6) * smooth((FAR - 4 - d) / 34)
      if taken(x, y) then n.dead, free = true, 0
      else for a = 0, 5 do if free > 0 and taken(x + 13 * cos(a * pi / 3), y + 13 * sin(a * pi / 3)) then free = 0 end end end
      n.z, n.lava = h + UNDER + (add - UNDER) * free - (d > FAR - 12 and 2 or 0), free > 0.5 and lava or -1
    end
    n.up = n.z - n.h
    nodes[key] = n
    return n
  end
  local levels = {}
  local function small(ci, ck) -- whether that large square is cut into four
    local key = ci * 1048576 + ck
    if levels[key] == nil then levels[key] = (measure(near, (2 * ci + 1) * G, (2 * ck + 1) * G)) < NEAR end
    return levels[key]
  end
  local function height(i, k) -- on the side of a large square there is no corner of its own
    if i % 2 == 1 and k % 2 == 0 and not (small((i - 1) / 2, k / 2) and small((i - 1) / 2, k / 2 - 1)) then return (node(i - 1, k).z + node(i + 1, k).z) / 2 end
    if i % 2 == 0 and k % 2 == 1 and not (small(i / 2, (k - 1) / 2) and small(i / 2 - 1, (k - 1) / 2)) then return (node(i, k - 1).z + node(i, k + 1).z) / 2 end
    return node(i, k).z
  end
  local corners = {}
  local function corner(i, k) -- { x, y, z, normal, steep, lava }
    local key = i * 1048576 + k
    local c = corners[key]
    if c then return c end
    local n, step = node(i, k), 1
    if i % 2 == 0 and k % 2 == 0 and not (small(i / 2, k / 2) or small(i / 2 - 1, k / 2) or small(i / 2, k / 2 - 1) or small(i / 2 - 1, k / 2 - 1)) then step = 2 end
    local gx, gy = (node(i + step, k).z - node(i - step, k).z) / (2 * step * G), (node(i, k + step).z - node(i, k - step).z) / (2 * step * G)
    if gx * gx + gy * gy > 400 then gx, gy = 0, 0 end -- beside a hole of the map
    local g = sqrt(gx * gx + gy * gy)
    local l = sqrt(1 + g * g)
    c = { x = n.x, y = n.y, z = height(i, k), nx = -gx / l, ny = -gy / l, nz = 1 / l, steep = ROCK and g - look.steep + 0.22 * noise(n.x / 5, n.y / 5) or -1, lava = n.lava, up = n.up, dead = n.dead }
    corners[key] = c
    return c
  end

  local function draw(material, a, b, c, how)
    local function uv(q)
      if how and how ~= 3 then
        local u, v = (how == 1 and q.y or q.x) / look.rock, (how == 4 and q.y or -q.z) / look.rock
        if look.wild then u, v = u + look.wild * noise(q.x / 61 + q.z / 57, q.y / 61), v + look.wild * noise(q.y / 67 + 7, q.x / 67 - q.z / 59) end
        return { u, v }
      elseif how == 3 then return { q.x / 16, q.y / 16 } end
      return { q.x / look.ground, q.y / look.ground }
    end
    tri(part(material), { { a.x, a.y, a.z }, uv(a), { a.nx, a.ny, a.nz } }, { { b.x, b.y, b.z }, uv(b), { b.nx, b.ny, b.nz } }, { { c.x, c.y, c.z }, uv(c), { c.nx, c.ny, c.nz } })
  end
  local function between(a, b, key)
    local t = a[key] / (a[key] - b[key])
    t = max(0.02, min(0.98, t))
    local c = {}
    for _, f in ipairs({ 'x', 'y', 'z', 'nx', 'ny', 'nz', 'steep', 'lava' }) do c[f] = a[f] + (b[f] - a[f]) * t end
    return c
  end
  -- Cuts a triangle where `key` is 0. yes(a, b, c) gets what is above it, no(a, b, c) the rest
  local function cut(a, b, c, key, yes, no)
    local p, q, r = a[key] > 0, b[key] > 0, c[key] > 0
    if p == q and q == r then return (p and yes or no)(a, b, c) end
    if q ~= p and q ~= r then a, b, c = b, c, a elseif r ~= p and r ~= q then a, b, c = c, a, b end -- now a is alone on its side
    local one, two = a[key] > 0 and yes or no, a[key] > 0 and no or yes
    local ab, ac = between(a, b, key), between(a, c, key)
    one(a, ab, ac)
    two(ab, b, c)
    two(ab, c, ac)
  end
  local function plain(a, b, c) draw(GROUND, a, b, c) end
  local function rock(a, b, c) -- its picture comes from the side it looks to
    local x, y, z = abs(a.nx + b.nx + c.nx), abs(a.ny + b.ny + c.ny), a.nz + b.nz + c.nz
    draw(ROCK, a, b, c, look.wild and z > max(x, y) and 4 or x > y and 1 or 2)
  end
  local function hot(a, b, c) draw(LAVA, a, b, c, 3) end
  local function cold(a, b, c) cut(a, b, c, 'steep', rock, plain) end
  local function triangle(a, b, c) cut(a, b, c, 'lava', hot, cold) end

  local squares = 0
  local function square(a, b, c, d)
    if a.dead or b.dead or c.dead or d.dead or max(a.up, b.up, c.up, d.up) < -0.55 then return end
    squares = squares + 1
    if abs(a.z - c.z) < abs(b.z - d.z) then
      triangle(a, b, c)
      triangle(a, c, d)
    else
      triangle(a, b, d)
      triangle(b, c, d)
    end
  end

  local seed = 1 + floor(abs(way[1].x * 7 + way[1].y * 13)) % 9973
  local function rand(a, b)
    seed = (seed * 16807) % 2147483647
    return a + (b - a) * seed / 2147483647
  end
  local level_ = { tx = 1, ty = 0, nx = 0, ny = 1 }
  local function boulder(x, y, z, r)
    level_.x, level_.y = x, y
    stone(part(ROCK or GROUND), level_, 0, 0, z, r, rand, r > 0.8 and 8 or 6)
  end

  local n = CHUNK / G / 2 -- large squares
  for _, o in ipairs(chunks) do
    local mx, my = (o.i + 0.5) * CHUNK, (o.k + 0.5) * CHUNK
    near = {}
    for _, p in ipairs(pieces) do
      local dx, dy = mx - p[1], my - p[2]
      if dx * dx + dy * dy < (FAR + 86 + EVERY) ^ 2 then near[#near + 1] = p end
    end
    if near[1] then
      local _, z = measure(near, mx, my)
      shapes.from({ mx, my, z })
      for i = o.i * n, o.i * n + n - 1 do
        for k = o.k * n, o.k * n + n - 1 do
          if (measure(near, (2 * i + 1) * G, (2 * k + 1) * G)) < FAR + 2 * G then
            if small(i, k) then
              for a = 2 * i, 2 * i + 1 do
                for b = 2 * k, 2 * k + 1 do
                  square(corner(a, b), corner(a + 1, b), corner(a + 1, b + 1), corner(a, b + 1))
                  local c = node(a, b)
                  if look.stones > 0 and c.d > EDGE and c.d < NEAR and rand(0, 1) < look.stones and not c.dead and c.lava < -0.5 then
                    local big = c.d > EDGE + 7 and rand(0, 1) < 0.22
                    boulder(c.x + rand(-1, 1), c.y + rand(-1, 1), max(c.z, c.h) - 0.05, big and rand(0.8, 2.1) or rand(0.2, 0.6))
                  end
                end
              end
            else square(corner(2 * i, 2 * k), corner(2 * i + 2, 2 * k), corner(2 * i + 2, 2 * k + 2), corner(2 * i, 2 * k + 2)) end
          end
        end
        shapes.emit()
        pace()
      end
    end
  end
  near = pieces

  -- where the car hit something there is something: a rock
  for i = 1, #hits - 4, 5 do
    local x, y = hits[i], hits[i + 1]
    local z = ground(x, y, hits[i + 2])
    if z > -900 and not taken(x, y) then
      shapes.from({ x, y, z })
      boulder(x, y, z + 0.25, 1.25)
    end
  end
  shapes.emit(true)
  for i, c in ipairs(cones) do
    if i <= 2 then
      local h = ground(c.x, c.y, 0)
      if h > -900 then smoke({ c.x, c.y, h + TALL * (1 - CRATER / CONE) ^ 1.35 - DEEP + 1 }) end
    end
  end
  return { squares = squares, tops = #cones }
end

return M
