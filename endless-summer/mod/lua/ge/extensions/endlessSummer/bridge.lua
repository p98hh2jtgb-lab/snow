-- Endless Summer: a new look for one bridge, the one the player chose by standing on it.
--
-- Nothing of the bridge itself is moved or changed. It is measured with rays from above: where its deck runs, how wide
-- it is, how high its walls are. Then new parts are laid round it: a new road, something new over the old walls, lamps and
-- what else belongs to the design, see DESIGNS. Taking them away leaves the bridge as it was.
-- The parts are ProceduralMesh objects like those of the game's track builder. More than some 20000 triangles in one of
-- them hang the game, so there are many small ones.

local util = require('ge/extensions/endlessSummer/util')
local abs, ceil, cos, floor, huge, max, min, pi, sin, sqrt = math.abs, math.ceil, math.cos, math.floor, math.huge, math.max, math.min, math.pi,
  math.sin, math.sqrt

local M = {
  busy = false,   -- still measuring or building
  info = nil,     -- { length, height, towers, arches, gates, lamps } of the bridge that stands
  problem = nil,  -- why there is none, for the panel
}

local FILE = '/art/endlessSummer/bridge/main.materials.json'
local MESH, LIGHT = 'endlessSummer_bridge_', 'endlessSummer_bridge_light_'
local ROAD, STONE, GLASS, BEACON, RED, WHITE, IRON = MESH .. 'road', MESH .. 'stone', MESH .. 'glass', MESH .. 'beacon', MESH .. 'red', MESH .. 'white', MESH .. 'iron'
local RACE, BOARD, FENCE, BLOOM, BLOCK, BALUSTRADE = MESH .. 'race', MESH .. 'board', MESH .. 'fence', MESH .. 'bloom', MESH .. 'block', MESH .. 'balus'

local SLICE = 0.004       -- seconds of work per frame
local STEP = 4            -- metres between two measured sections
local LONGEST = 3000      -- metres in each direction
local REACH = 16          -- metres from the middle of the deck to its edge at most
local LIFT = 0.03         -- the new surface lies this much above the old one
local CHUNK, FULL = 160, 6000 -- metres and triangles of one mesh
local TRUSS = 2.6         -- metres, height of the truss under the deck
local LAMP_EVERY = 4      -- a pair of lamps at every fourth hanger
local RAISE = 0.05        -- metres of the new wall above the old one
local LIGHTS, LIGHTS_FAR = 14, 160 -- real lights at night, moved to the lamps nearest to the camera

local clock = os.clockhp or os.clock
local job, sliceEnd = nil, 0
local known = nil         -- the measured bridge { at = {x, y, z}, sections, length, ... }
local names = {}          -- the meshes that stand
local lamps, lit, wait = {}, false, 0
local lights = {}         -- { name, lamp }

local function pace()
  if job and coroutine.running() == job and clock() > sliceEnd then coroutine.yield() end
end

-- measuring -----------------------------------------------------------------------------------

local from, DOWN = vec3(0, 0, 0), vec3(0, 0, -1)
local terrain

-- Height of what lies under a point, at most `depth` below it, else nil
local function down(x, y, z, depth)
  from:set(x, y, z)
  local d = castRayStatic(from, DOWN, depth)
  return d < depth - 1e-4 and z - d or nil
end

local function terrainAt(x, y)
  if not terrain then return nil end
  from:set(x, y, 0)
  return terrain:getHeight(from)
end

local function isBuilt(x, y, z)
  local ground = terrainAt(x, y)
  return not ground or z - ground > 0.05
end

-- `a` fails the test and `b` passes it: where between them does it change?
local function border(a, b, test)
  for _ = 1, 6 do
    local mid = (a + b) / 2
    if test(mid) then b = mid else a = mid end
  end
  return (a + b) / 2
end

-- One side of a section, seen from the middle of the deck. All are metres from the middle:
-- edge = where the deck ends, at a wall or a drop, or nil. kerb = where a raised walkway begins. wall = height of the wall or 0,
-- out = its far side, rim = the far side of everything, drop = nothing but air beside it, z = the deck at the edge
local function side(x, y, z, nx, ny)
  local function at(off) return down(x + nx * off, y + ny * off, z + 3, 9) end
  local last, off, kerb = z, 0, nil
  local older = z -- the height half a metre back, last is the one a quarter back
  -- A wall can rise in one step or have a sloping foot. Is there one at `off`, how high is what it stands on, and where does it begin?
  local function wallAt(off, h)
    if h <= older + 0.3 then return end
    local base = older
    local face = border(max(0, off - 0.5), off, function(o) local v = at(o) return v and v > base + 0.1 end)
    if kerb and kerb > face - 0.1 then kerb = nil end
    return base, face
  end
  while off < REACH do
    local before = off
    off = off + 0.25
    local h = at(off)
    if not h or h < last - 0.3 then
      local edge = border(before, off, function(o) local v = at(o) return not v or v < last - 0.3 end)
      local rim = at(edge - 0.04)
      local base, face
      if rim then base, face = wallAt(edge - 0.04, rim) end
      if base then -- so thin that it stood between two rays
        return { edge = face, wall = min(rim - base, 1.6), out = edge, rim = edge, z = base, kerb = kerb, drop = false }
      end
      return { edge = edge, wall = 0, out = edge, rim = edge, z = last, kerb = kerb, drop = not h or h < last - 1 }
    elseif h > older + 0.3 then
      local base, face = wallAt(off, h)
      local top, out = h, off
      while out < face + 1.6 do
        local v = at(out + 0.1)
        if not v or v < base + 0.2 then break end
        top, out = max(top, v), out + 0.1
      end
      if out < face + 1.6 then out = border(out + 0.1, out, function(o) local v = at(o) return v and v >= base + 0.2 end) end
      if out >= face + 1.6 then out = face + 0.4 end -- a building or a pylon, not a wall
      local rim = out
      for _ = 1, 10 do
        local o = rim + 0.25
        local v = at(o)
        if not v or v < base - 1 or not isBuilt(x + nx * o, y + ny * o, v) then break end
        rim = o
      end
      return { edge = face, wall = min(top - base, 1.6), out = out, rim = rim, z = base, kerb = kerb, drop = false }
    elseif not kerb and h > last + 0.06 then
      kerb = border(before, off, function(o) local v = at(o) return v and v > last + 0.06 end)
    end
    older, last = last, h
  end
  return { wall = 0 }
end

-- A section of the bridge at a point of the deck, across the way (tx, ty). The point moves to the middle of the deck.
local function section(x, y, z, tx, ty, like)
  local nx, ny = -ty, tx
  local left, right = side(x, y, z, nx, ny), side(x, y, z, -nx, -ny)
  if like then -- where the deck has no edge, it is as wide as before
    if not left.edge or left.edge > like.half * 1.6 then left = { edge = like.half, wall = 0, z = z } end
    if not right.edge or right.edge > like.half * 1.6 then right = { edge = like.half, wall = 0, z = z } end
  elseif not left.edge or not right.edge then
    return nil
  end
  for _, s in ipairs({ left, right }) do s.out, s.rim = s.out or s.edge, s.rim or s.edge end
  local shift = (left.edge - right.edge) / 2
  if abs(shift) > 0.02 then
    x, y = x + nx * shift, y + ny * shift
    z = down(x, y, z + 1, 2) or z
    for _, k in ipairs({ 'edge', 'out', 'rim', 'kerb' }) do
      left[k], right[k] = left[k] and left[k] - shift, right[k] and right[k] + shift
    end
  end
  return { x = x, y = y, z = z, tx = tx, ty = ty, left = left, right = right, half = (left.edge + right.edge) / 2 }
end

local function guarded(s) return s.left.wall > 0 or s.right.wall > 0 end
local function hangs(s) return guarded(s) or s.left.drop or s.right.drop end

-- The way the deck runs at a point: the longest line on it. Returns tx, ty or nil
local function direction(x, y, z)
  local best, sum = {}, 0
  for i = 0, 35 do
    local a = i * pi / 36
    local tx, ty, reach = cos(a), sin(a), 0
    for way = -1, 1, 2 do
      local h = z
      for d = 1, 60 do
        local px, py = x + tx * d * way, y + ty * d * way
        local v = down(px, py, h + 1, 2)
        if not v or abs(v - h) > 0.35 or not isBuilt(px, py, v) then break end
        h, reach = v, reach + 1
      end
      pace()
    end
    best[i] = reach
    sum = max(sum, reach)
  end
  if sum < 15 then return nil end
  local cx, cy = 0, 0 -- the middle of all lines that are nearly as long. A line has no front, so the angles count twice.
  for i = 0, 35 do
    if best[i] > sum * 0.93 then cx, cy = cx + cos(i * pi / 18), cy + sin(i * pi / 18) end
  end
  local a = math.atan2(cy, cx) / 2
  return cos(a), sin(a)
end

-- Follows the deck from a section to its end
local function follow(first, way, slope)
  local list, last, tx, ty = {}, first, first.tx * way, first.ty * way
  slope = slope * way
  local loose = 0 -- sections in a row that could be any road
  local function deckAt(d, tolerance)
    local x, y, want = last.x + tx * d, last.y + ty * d, last.z + slope * d
    local z = down(x, y, want + 1.5, 3)
    if z and abs(z - want) <= tolerance then return x, y, z end
  end
  while #list * STEP < LONGEST do
    local x, y, z = deckAt(STEP, 1)
    if not x then x, y, z = deckAt(STEP * 1.15, 1) end -- a joint may have a gap
    if not x then x, y, z = deckAt(STEP * 2, 1) end
    if not x then break end
    local s = section(x, y, z, tx, ty, last)
    if abs(s.half - last.half) > 0.3 then -- a joint in the way? Then it is as wide as ever a little before.
      x, y, z = deckAt(STEP - 0.8, 1)
      local other = x and section(x, y, z, tx, ty, last)
      if other and abs(other.half - last.half) < 0.1 then s = other end
    end
    loose = (hangs(s) and (guarded(s) or isBuilt(s.x, s.y, s.z))) and 0 or loose + 1
    if loose >= 6 then break end
    s.loose = loose > 0
    list[#list + 1] = s
    local d = sqrt((s.x - last.x) ^ 2 + (s.y - last.y) ^ 2)
    slope = (slope + (s.z - last.z) / d) / 2
    local back = list[#list - 3] or first
    d = sqrt((s.x - back.x) ^ 2 + (s.y - back.y) ^ 2)
    tx, ty, last = (s.x - back.x) / d, (s.y - back.y) / d, s
    pace()
  end
  while #list > 0 and list[#list].loose do
    list[#list] = nil
    last = list[#list] or first
  end
  local before = list[#list - 1]
  local most = deckAt(0.4, 0.3) and 0.5 or 0.05
  if before and (abs(before.left.edge - last.left.edge) > most or abs(before.right.edge - last.right.edge) > most) then
    list[#list] = nil -- so close to the end that one side was beyond it
    last = before
  end
  -- the exact end
  if last ~= first then
    local back = list[#list - 1] or first
    local d = sqrt((last.x - back.x) ^ 2 + (last.y - back.y) ^ 2)
    slope, tx, ty = (last.z - back.z) / d, (last.x - back.x) / d, (last.y - back.y) / d
  end
  local d = border(0, STEP, function(d)
    local x, y, z = deckAt(d, 0.15 + d * 0.05)
    return not x or not isBuilt(x, y, z)
  end) - 0.12
  if d > 0.3 then
    local x, y, z = deckAt(d, 0.5)
    local s = x and section(x, y, z, tx, ty, last)
    if s and (abs(s.left.edge - last.left.edge) > 0.08 or abs(s.right.edge - last.right.edge) > 0.08) then -- one side is beyond the end
      s = { x = x, y = y, z = z, tx = tx, ty = ty, half = last.half }
      for _, name in ipairs({ 'left', 'right' }) do
        s[name] = {}
        for k, v in pairs(last[name]) do s[name][k] = v end
        s[name].z = last[name].z + z - last.z
      end
    end
    if d > 1.2 then
      list[#list + 1] = s
    elseif #list > 0 and s then
      list[#list] = s -- two so close together would cross in a bend
    end
  end
  return list
end

local function blend(a, b, t) return a + (b - a) * t end

-- The way the deck runs at each section
local function align(list)
  for i, s in ipairs(list) do
    local p, n = list[max(1, i - 1)], list[min(#list, i + 1)]
    local d = sqrt((n.x - p.x) ^ 2 + (n.y - p.y) ^ 2)
    s.wasx, s.wasy, s.tx, s.ty = s.tx, s.ty, (n.x - p.x) / d, (n.y - p.y) / d
    s.nx, s.ny = -s.ty, s.tx
  end
end

-- More sections where the deck bends, so the new surface follows it
local function refine(list)
  local i = 1
  while i < #list do
    local a, b = list[i], list[i + 1]
    local d = sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
    local x, y, z = (a.x + b.x) / 2, (a.y + b.y) / 2, (a.z + b.z) / 2
    local h = d > 0.6 and down(x, y, z + 1, 2)
    if h and abs(h - z) > 0.02 then
      table.insert(list, i + 1, section(x, y, h, (b.x - a.x) / d, (b.y - a.y) / d, a))
    else
      i = i + 1
    end
    pace()
  end
end

-- value(i) over the sections within `reach` metres of each, brought down to one number by `pick`
local function window(list, reach, value, pick)
  local out = {}
  for i = 1, #list do
    local near, k = {}, i
    while k > 1 and list[i].s - list[k - 1].s <= reach do k = k - 1 end
    while k <= #list and list[k].s - list[i].s <= reach do near[#near + 1] = value(k) k = k + 1 end
    out[i] = pick(near)
  end
  return out
end
local function median(v) table.sort(v) return v[ceil(#v / 2)] end
local function lowest(v) return min(unpack(v)) end
local function highest(v) return max(unpack(v)) end
local function mean(v) local sum = 0 for _, x in ipairs(v) do sum = sum + x end return sum / #v end

-- Height of the ground or the bed of a river under a point beside the deck
local function below(x, y, z)
  local ground = terrainAt(x, y)
  if ground and ground > z - 0.3 then return ground end
  return down(x, y, z - 0.3, 500) or ground or z - 60
end

-- The picture of the deck can lie higher than what the wheels touch
local function pictureLift(list)
  local found = {}
  for k = 1, 12 do
    local s = list[max(1, floor(#list * k / 13))]
    local ok, hit = pcall(castRay, vec3(s.x, s.y, s.z + 1.5), vec3(s.x, s.y, s.z - 0.5), false, true)
    local z = ok and hit and hit.pt and tonumber(hit.pt.z)
    if z and z - s.z < 0.3 then found[#found + 1] = max(0, z - s.z) end
    pace()
  end
  return #found > 0 and median(found) or 0
end

M.NONE = 'There is no bridge under the car. Drive onto it, then choose its look.'

-- Measures the whole bridge under a point. Returns it, or nil and what is wrong
local function measure(at)
  terrain = core_terrain.getTerrain()
  local z = down(at[1], at[2], at[3] + 1, 8)
  local tx, ty
  if z then tx, ty = direction(at[1], at[2], z) end
  if not tx then return nil, M.NONE end
  local first = section(at[1], at[2], z, tx, ty)
  if not first then return nil, M.NONE end
  for _, far in ipairs({ 6, 12 }) do -- the way from the middle of the deck behind to the middle in front
    local ends = {}
    for way = -1, 1, 2 do
      local x, y = first.x + tx * far * way, first.y + ty * far * way
      local h = down(x, y, first.z + 2.5, 5)
      local s = h and section(x, y, h, tx, ty)
      if s and abs(s.half - first.half) < 0.5 then ends[#ends + 1] = s end
      pace()
    end
    if #ends == 2 then
      local dx, dy = ends[2].x - ends[1].x, ends[2].y - ends[1].y
      local d = sqrt(dx * dx + dy * dy)
      tx, ty = dx / d, dy / d
      first = section(first.x, first.y, first.z, tx, ty, first)
    end
  end
  local a, b = down(first.x + tx * 2, first.y + ty * 2, first.z + 1, 2), down(first.x - tx * 2, first.y - ty * 2, first.z + 1, 2)
  local slope = a and b and (a - b) / 4 or 0
  local list = {}
  local back = follow(first, -1, slope)
  for i = #back, 1, -1 do
    local s = back[i]
    s.left, s.right = s.right, s.left
    list[#list + 1] = s
  end
  list[#list + 1] = first
  for _, s in ipairs(follow(first, 1, slope)) do list[#list + 1] = s end
  if #list < 4 then return nil, M.NONE end
  refine(list)
  align(list)
  for i = 2, #list - 1 do -- in a bend they were measured at a slant
    local s = list[i]
    if abs(s.tx * s.wasy - s.ty * s.wasx) > 0.012 then
      local new = section(s.x, s.y, s.z, s.tx, s.ty, s)
      if abs(new.half - s.half) < 0.3 then list[i] = new end
      pace()
    end
  end
  align(list)

  local length, high = 0, 0
  for i, s in ipairs(list) do
    local p = list[max(1, i - 1)]
    if i > 1 then length = length + sqrt((s.x - p.x) ^ 2 + (s.y - p.y) ^ 2) end
    s.s = length
  end
  for _, name in ipairs({ 'left', 'right' }) do
    local way = name == 'left' and 1 or -1
    -- a kerb goes on for a while, a joint that is crossed at an angle does not
    local kerb = window(list, 14, function(i) return list[i][name].kerb or huge end, median)
    for i, s in ipairs(list) do s[name].kerb = kerb[i] < huge and kerb[i] or nil end
    -- one post or a chip in the wall must not show in the new one, but it has to cover the old one everywhere
    local wall = window(list, 9, function(i) return list[i][name].wall end, median)
    local edge = window(list, 4.5, function(i) return list[i][name].edge end, lowest)
    local usual = window(list, 14, function(i) return list[i][name].edge end, median)
    for i = 1, #list do edge[i] = max(edge[i], usual[i] - 0.25) end
    local out = window(list, 4.5, function(i) return list[i][name].out end, highest)
    local rim = window(list, 30, function(i) return list[i][name].rim end, highest)
    for i, s in ipairs(list) do s.wide = rim[i] end
    local smooth = window(list, 30, function(i) return list[i].wide end, mean)
    for i, s in ipairs(list) do
      local e = s[name]
      if wall[i] > 0.25 and e.wall > 0 then
        e.wall, e.edge, e.out = wall[i], edge[i], max(out[i], edge[i] + 0.15)
      elseif e.drop then
        e.wall, e.out = 0.9, e.edge + 0.35 -- nothing keeps the cars on it, so it gets a wall of its own
      else
        e.wall = 0
      end
      e.plane = max(smooth[i], e.out) + 1.25 -- where the cables and the truss run
      local x, y = s.x + s.nx * e.plane * way, s.y + s.ny * e.plane * way
      e.ground = below(x, y, s.z)
      high = max(high, s.z - e.ground)
    end
    pace()
  end
  if length < 20 or high < 1.5 then return nil, M.NONE end

  -- the road between the walkways, in five columns from right to left
  for _, s in ipairs(list) do
    local function border(e) return e.kerb or e.wall > 0 and e.edge - 0.55 or e.edge - 0.05 end
    local l, r = border(s.left), border(s.right)
    s.road = {}
    for k = 0, 4 do
      local off = blend(-r, l, k / 4)
      local spot = k == 0 and s.right.kerb and off + 0.08 or k == 4 and s.left.kerb and off - 0.08 or off -- not on the walkway
      local h = down(s.x + s.nx * spot, s.y + s.ny * spot, s.z + 0.6, 1.4)
      s.road[k + 1] = { off = off, z = h or s.z }
    end
    pace()
  end
  for i, k in pairs({ [1] = 2, [#list] = #list - 1 }) do -- at the very end a ray can miss the deck
    local s, like = list[i], list[k]
    for c = 1, 5 do
      local usual = s.z + like.road[c].z - like.z
      if abs(s.road[c].z - usual) > 0.12 then s.road[c].z = usual end
    end
  end
  -- no bump of the old deck may look through the new one
  local lift = pictureLift(list)
  for i = 2, #list do
    local a, b = list[i - 1], list[i]
    for k = 1, 5 do
      for t = 0.33, 0.7, 0.33 do
        local p, q = a.road[k], b.road[k]
        local inner = k == 1 and 0.08 or k == 5 and -0.08 or 0
        local x = blend(a.x + a.nx * (p.off + inner), b.x + b.nx * (q.off + inner), t)
        local y = blend(a.y + a.ny * (p.off + inner), b.y + b.ny * (q.off + inner), t)
        local z = blend(p.z, q.z, t)
        local h = down(x, y, z + 0.5, 1)
        if h and h - z > 0.005 then p.z, q.z = p.z + min(h - z, 0.15), q.z + min(h - z, 0.15) end
      end
    end
    pace()
  end
  local flat = window(list, 14, function(i) return list[i].z end, mean)
  for i, s in ipairs(list) do s.flat = flat[i] end
  return { at = at, list = list, length = length, height = high, lift = LIFT + lift }
end

-- building ------------------------------------------------------------------------------------

local parts, triangles, origin, meshes = {}, 0, nil, 0

local function part(material)
  local p = parts[material]
  if not p then
    p = { verts = {}, uvs = {}, normals = {}, faces = {}, material = material }
    parts[material] = p
  end
  return p
end

-- Points are { x, y, z }. A face has four corners in a row round it, uv is { u, v } for each. It looks where (ox, oy, oz) points.
-- The engine wants the corners clockwise, seen from the side that shows.
local function quad(p, a, b, c, d, ua, ub, uc, ud, ox, oy, oz)
  local e1x, e1y, e1z, e2x, e2y, e2z = c[1] - a[1], c[2] - a[2], c[3] - a[3], d[1] - b[1], d[2] - b[2], d[3] - b[3]
  local nx, ny, nz = e1y * e2z - e1z * e2y, e1z * e2x - e1x * e2z, e1x * e2y - e1y * e2x
  local size = sqrt(nx * nx + ny * ny + nz * nz)
  if size < 1e-9 then return end
  if nx * ox + ny * oy + nz * oz > 0 then b, d, ub, ud = d, b, ud, ub else size = -size end
  local v, u, n, f = p.verts, p.uvs, p.normals, p.faces
  local i, k = #v, #n
  n[k + 1] = { x = nx / size, y = ny / size, z = nz / size }
  for _, q in ipairs({ a, b, c, d }) do v[#v + 1] = { x = q[1] - origin[1], y = q[2] - origin[2], z = q[3] - origin[3] } end
  for _, q in ipairs({ ua, ub, uc, ud }) do u[#u + 1] = { u = q[1], v = q[2] } end
  for _, q in ipairs({ 0, 1, 2, 0, 2, 3 }) do f[#f + 1] = { v = i + q, u = i + q, n = k } end
  triangles = triangles + 2
end

local PLAIN = { 0.2, 0.5 } -- a spot of the steel without rivets
local SMOOTH = { 0.3, 0.5 } -- and of the stone without joints

-- Four sides between two rings of four corners { left front, right front, right back, left back }. The faces look away from the middle.
-- `plain`: without rivets. `ends`: 1 closes the first ring, 2 the second, 3 both
local function hull(p, low, high, plain, ends)
  local mx, my, mz = 0, 0, 0
  for i = 1, 4 do
    mx, my, mz = mx + (low[i][1] + high[i][1]) / 8, my + (low[i][2] + high[i][2]) / 8, mz + (low[i][3] + high[i][3]) / 8
  end
  for i = 1, 4 do
    local k = i % 4 + 1
    local a, b, c, d = low[i], low[k], high[k], high[i]
    local ox, oy, oz = (a[1] + b[1] + c[1] + d[1]) / 4 - mx, (a[2] + b[2] + c[2] + d[2]) / 4 - my, (a[3] + b[3] + c[3] + d[3]) / 4 - mz
    if plain then
      quad(p, a, b, c, d, plain, plain, plain, plain, ox, oy, oz)
    elseif p.material == BLOCK then -- its picture is 4 m of a wall, and it runs on from one stone to the next
      local w = sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2) / 8
      local u, v, h = i % 2 * 0.5, a[3] / 4, d[3] / 4
      quad(p, a, b, c, d, { u - w, v }, { u + w, v }, { u + w, h }, { u - w, h }, ox, oy, oz)
    else
      local w = sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2)
      local l = sqrt((a[1] - d[1]) ^ 2 + (a[2] - d[2]) ^ 2 + (a[3] - d[3]) ^ 2) / max(w, 0.2)
      quad(p, a, b, c, d, { 0, 0 }, { 1, 0 }, { 1, l }, { 0, l }, ox, oy, oz)
    end
  end
  for e, r in ipairs({ low, high }) do
    if ends == 3 or ends == e then
      local ox, oy, oz = (r[1][1] + r[3][1]) / 2 - mx, (r[1][2] + r[3][2]) / 2 - my, (r[1][3] + r[3][3]) / 2 - mz
      local uv = plain or PLAIN
      quad(p, r[1], r[2], r[3], r[4], uv, uv, uv, uv, ox, oy, oz)
    end
  end
end

-- An upright box in the frame of a section: `off` metres to the left of the middle, `along` metres on the way
local function point(f, off, along, z) return { f.x + f.nx * off + f.tx * along, f.y + f.ny * off + f.ty * along, z } end
local function ring(f, off, along, z, wide, deep)
  local w, d = wide / 2, deep / 2
  return { point(f, off - w, along - d, z), point(f, off + w, along - d, z), point(f, off + w, along + d, z), point(f, off - w, along + d, z) }
end
local function box(p, f, off, along, z0, z1, wide, deep, plain, ends, topWide, topDeep)
  hull(p, ring(f, off, along, z0, wide, deep), ring(f, off, along, z1, topWide or wide, topDeep or deep), plain, ends)
end

-- A beam from one point to another, `wide` across and `high` upwards
local function beam(p, a, b, wide, high, plain, ends)
  local dx, dy, dz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
  local flat, l = sqrt(dx * dx + dy * dy), sqrt(dx * dx + dy * dy + dz * dz)
  if l < 0.01 then return end
  local sx, sy = 1, 0
  if flat > 0.001 then sx, sy = -dy / flat, dx / flat end
  -- up = way x side
  local ux, uy, uz = -dz * sy / l, dz * sx / l, (dx * sy - dy * sx) / l
  if uz > 0 then ux, uy, uz = -ux, -uy, -uz end
  local w, h = wide / 2, high / 2
  local function around(q)
    local function corner(s, u) return { q[1] + sx * s * w + ux * u * h, q[2] + sy * s * w + uy * u * h, q[3] + uz * u * h } end
    return { corner(-1, -1), corner(1, -1), corner(1, 1), corner(-1, 1) }
  end
  hull(p, around(a), around(b), plain, ends)
end

-- A round bar through points, `r` its radius or one for each point. (sx, sy) is level and across the whole bar.
-- points.before and points.after, if given, are where it comes from and goes to. `uv`: the spot of the picture, else PLAIN
local function tube(p, points, r, sides, sx, sy, uv)
  local rings = {}
  uv = uv or PLAIN
  for i, q in ipairs(points) do
    local a, b = points[i - 1] or points.before or q, points[i + 1] or points.after or q
    local dx, dy, dz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
    local l = sqrt(dx * dx + dy * dy + dz * dz)
    local ux, uy, uz = -dz * sy / l, dz * sx / l, (dx * sy - dy * sx) / l
    local radius = type(r) == 'table' and r[i] or r
    rings[i] = {}
    for k = 0, sides - 1 do
      local c, s = cos(2 * pi * k / sides), sin(2 * pi * k / sides)
      local nx, ny, nz = sx * c + ux * s, sy * c + uy * s, uz * s
      rings[i][k] = { q[1] + nx * radius, q[2] + ny * radius, q[3] + nz * radius, nx, ny, nz }
    end
  end
  local v, n = p.verts, p.normals
  for i = 2, #rings do
    for k = 0, sides - 1 do
      local a, b, c, d = rings[i - 1][k], rings[i - 1][(k + 1) % sides], rings[i][(k + 1) % sides], rings[i][k]
      local first, at = #n, #v
      quad(p, a, b, c, d, uv, uv, uv, uv, a[4] + c[4], a[5] + c[5], a[6] + c[6])
      if #v > at then -- round, not with edges: a normal of its own for each corner
        n[first + 1] = nil
        for j = at + 1, #v do
          local best, dist = a, huge
          for _, q in ipairs({ a, b, c, d }) do
            local far = abs(q[1] - origin[1] - v[j].x) + abs(q[2] - origin[2] - v[j].y) + abs(q[3] - origin[3] - v[j].z)
            if far < dist then best, dist = q, far end
          end
          n[#n + 1] = { x = best[4], y = best[5], z = best[6] }
        end
        for j = #p.faces - 5, #p.faces do p.faces[j].n = first + p.faces[j].v - at end
      end
    end
  end
end

-- Hands what is built so far to the engine
local function emit(all)
  if triangles == 0 or not all and triangles < FULL then return end
  local list = {}
  for _, p in pairs(parts) do list[#list + 1] = p end
  table.sort(list, function(a, b) return a.material < b.material end)
  local name = MESH .. #names + 1
  local old = scenetree.findObject(name)
  if old then old:delete() end
  local obj = createObject('ProceduralMesh')
  obj.canSave = false
  obj:registerObject(name)
  scenetree.MissionGroup:addObject(obj)
  names[#names + 1] = name
  obj:createMesh({ list })
  obj:setPosition(vec3(origin[1], origin[2], origin[3]))
  parts, triangles, meshes = {}, 0, meshes + 1
  coroutine.yield()
end

-- The bridge at `s` metres from its start: place, way, and by side the plane of the cables, the ground and the wall
local function frameAt(list, s)
  local i = 1
  local lo, hi = 1, #list
  while hi - lo > 1 do
    local mid = floor((lo + hi) / 2)
    if list[mid].s <= s then lo = mid else hi = mid end
  end
  i = lo
  local a, b = list[i], list[i + 1]
  local t = max(0, min(1, (s - a.s) / max(0.01, b.s - a.s)))
  local f = { s = s }
  for _, k in ipairs({ 'x', 'y', 'z', 'flat', 'tx', 'ty' }) do f[k] = blend(a[k], b[k], t) end
  local l = sqrt(f.tx * f.tx + f.ty * f.ty)
  f.tx, f.ty = f.tx / l, f.ty / l
  f.nx, f.ny = -f.ty, f.tx
  for _, name in ipairs({ 'left', 'right' }) do
    local p, q = a[name], b[name]
    local e = {}
    for _, k in ipairs({ 'edge', 'out', 'plane', 'ground', 'z' }) do e[k] = blend(p[k], q[k], t) end
    e.wall = p.wall > 0 and q.wall > 0 and blend(p.wall, q.wall, t) or 0
    e.tall = p.wall > 0 and q.wall > 0 and blend(p.tall, q.tall, t) or 0
    f[name] = e
  end
  return f
end

local SIDES = { { 'left', 1 }, { 'right', -1 } }

-- What runs on top of the walls. `on(end, off, up)`: a point on them at the end 1 or 2 of the piece, metres from the middle of
-- the wall and above its top. `at(metres)`: a frame there
local rails = {}

-- calls f(metres) for every `every` metres between two sections
local function each(a, b, every, f)
  for k = ceil(a.s / every), ceil(b.s / every) - 1 do f(k * every) end
end

function rails.hand(a, b, look, on, at)
  local steel = part(look.steel)
  beam(steel, on(1, 0, 0.2), on(2, 0, 0.2), 0.05, 0.05, PLAIN)
  beam(steel, on(1, 0, 0.42), on(2, 0, 0.42), 0.1, 0.07, PLAIN)
  each(a, b, 2, function(s)
    local f, z = at(s)
    box(steel, f, 0, 0, z, z + 0.4, 0.06, 0.06, PLAIN)
  end)
end

-- Four slim bars, leaning out a little
function rails.slim(a, b, look, on, at)
  local steel = part(look.steel)
  for k = 1, 4 do
    local thick = k == 4 and 0.09 or 0.035
    beam(steel, on(1, 0.05 * k, 0.17 * k), on(2, 0.05 * k, 0.17 * k), thick, thick, PLAIN)
  end
  each(a, b, 2, function(s)
    local f, z, way = at(s)
    beam(steel, point(f, 0, 0, z - 0.02), point(f, 0.2 * way, 0, z + 0.7), 0.05, 0.12, PLAIN)
  end)
end

-- The fence of a race track, bent over the road at the top
function rails.fence(a, b, look, on, at)
  local iron, fence = part(IRON), part(FENCE)
  local ua = (a.s - floor(a.s)) * 2
  local ub = ua + (b.s - a.s) * 2
  local out = on(1, 1, 0)
  local mid = on(1, 0, 0)
  for _, r in ipairs({ { 0, 0, 0, 1.9, 0, 3.8 }, { 0, 1.9, -0.45, 2.35, 3.8, 5.1 } }) do
    quad(fence, on(1, r[1], r[2]), on(1, r[3], r[4]), on(2, r[3], r[4]), on(2, r[1], r[2]), { ua, r[5] }, { ua, r[6] }, { ub, r[6] }, { ub, r[5] },
      mid[1] - out[1], mid[2] - out[2], 0)
  end
  beam(iron, on(1, 0, 1.9), on(2, 0, 1.9), 0.05, 0.05, PLAIN)
  beam(iron, on(1, -0.45, 2.35), on(2, -0.45, 2.35), 0.05, 0.05, PLAIN)
  each(a, b, 4, function(s)
    local f, z, way = at(s)
    beam(iron, point(f, 0.06 * way, 0, z - 0.02), point(f, 0.06 * way, 0, z + 1.9), 0.09, 0.09, PLAIN)
    beam(iron, point(f, 0.06 * way, 0, z + 1.9), point(f, -0.4 * way, 0, z + 2.37), 0.07, 0.07, PLAIN)
  end)
end

-- Road, walkways, walls and what runs on top of them between two sections
local function deck(a, b, lift, look)
  local road, stone = part(MESH .. look.road), part(STONE)
  local la, lb = a.s / 12, b.s / 12
  local function at(s, off, z) return { s.x + s.nx * off, s.y + s.ny * off, z } end
  for k = 1, 4 do
    local p, q, r, t = a.road[k], a.road[k + 1], b.road[k + 1], b.road[k]
    quad(road, at(a, p.off, p.z + lift), at(a, q.off, q.z + lift), at(b, r.off, r.z + lift), at(b, t.off, t.z + lift),
      { (k - 1) / 4, la }, { k / 4, la }, { k / 4, lb }, { (k - 1) / 4, lb }, 0, 0, 1)
  end
  for _, w in ipairs(SIDES) do
    local e, g, way = a[w[1]], b[w[1]], w[2]
    if e.wall > 0 and g.wall > 0 then
      local last = way == 1 and 5 or 1
      local ra, rb = a.road[last], b.road[last]
      local fa, fb = e.edge - 0.04, g.edge - 0.04        -- the inner face
      local za, zb = max(e.z, ra.z), max(g.z, rb.z)      -- the walkway
      local ox, oy = a.nx * way, a.ny * way
      -- `skin`: { material, v below, v above, metres of the way in one picture }. The arrows on it point the way of the traffic.
      local function face(skin, o1, z1, o2, z2, p1, y1, p2, y2, x, y, z)
        local u1, u2 = -way * a.s / skin[4], -way * b.s / skin[4]
        quad(part(skin[1]), at(a, o1 * way, z1), at(a, o2 * way, z2), at(b, p2 * way, y2), at(b, p1 * way, y1),
          { u1, skin[2] }, { u1, skin[3] }, { u2, skin[3] }, { u2, skin[2] }, x, y, z)
      end
      local ka, kb = abs(ra.off), abs(rb.off)
      if za - ra.z > 0.03 or zb - rb.z > 0.03 then face({ STONE, 0.4, 0.45, 2 }, ka, ra.z, ka, za + lift, kb, rb.z, kb, zb + lift, -ox, -oy, 0) end
      face({ STONE, 0.36, 0.6, 2 }, ka, za + lift, fa, za + lift, kb, zb + lift, fb, zb + lift, 0, 0, 1)
      local ta, tb = e.z + e.tall + RAISE, g.z + g.tall + RAISE
      local oa, ob = e.out + 0.05, g.out + 0.05
      face(look.inner, fa, za, fa, ta, fb, zb, fb, tb, -ox, -oy, 0)
      if look.foot then -- the outer face in two parts: the wall, and the edge of the deck under it
        face(look.outer, oa, za - 0.1, oa, ta, ob, zb - 0.1, ob, tb, ox, oy, 0)
        face(look.foot, oa, a.z - 0.9, oa, za - 0.1, ob, b.z - 0.9, ob, zb - 0.1, ox, oy, 0)
      else
        face(look.outer, oa, a.z - 0.9, oa, ta, ob, b.z - 0.9, ob, tb, ox, oy, 0)
      end
      local ca, cb, da, db = fa - 0.07, fb - 0.07, oa + 0.09, ob + 0.09
      face(look.cap, ca, ta, ca, ta + 0.14, cb, tb, cb, tb + 0.14, -ox, -oy, 0)                        -- the stone on top
      face(look.cap, ca, ta + 0.14, da, ta + 0.14, cb, tb + 0.14, db, tb + 0.14, 0, 0, 1)
      face(look.cap, da, ta, da, ta + 0.14, db, tb, db, tb + 0.14, ox, oy, 0)
      face(look.cap, oa, ta, da, ta, ob, tb, db, tb, 0, 0, -1)
      -- a closed end where the wall begins or ends
      for _, c in ipairs({ { a, a.first or a[w[1]].starts, -1, fa, oa, za, ta }, { b, b.last or b[w[1]].ends, 1, fb, ob, zb, tb } }) do
        if c[2] then
          quad(stone, at(c[1], c[4] * way, c[6] - 0.3), at(c[1], c[5] * way, c[6] - 0.3), at(c[1], c[5] * way, c[7] + 0.14), at(c[1], c[4] * way, c[7] + 0.14),
            { 0.1, 0.3 }, { 0.3, 0.3 }, { 0.3, 0.7 }, { 0.1, 0.7 }, c[1].tx * c[3], c[1].ty * c[3], 0)
        end
      end
      if look.rail then
        local ma, mb = (fa + oa) / 2, (fb + ob) / 2
        rails[look.rail](a, b, look, function(k, off, up)
          if k == 1 then return at(a, (ma + off) * way, ta + 0.14 + up) end
          return at(b, (mb + off) * way, tb + 0.14 + up)
        end, function(s)
          local t = (s - a.s) / (b.s - a.s)
          return { x = blend(a.x + a.nx * ma * way, b.x + b.nx * mb * way, t), y = blend(a.y + a.ny * ma * way, b.y + b.ny * mb * way, t),
            nx = a.nx, ny = a.ny, tx = a.tx, ty = a.ty }, blend(ta, tb, t) + 0.14, way
        end)
      end
    end
  end
end

-- Things that stand on the walls or beside them. f = a frame, w = one of SIDES ---------------------

-- Middle and top of the new wall
local function onWall(e) return (e.edge + e.out) / 2, e.z + e.tall + RAISE + 0.14 end

-- A bunch of flowers. kind: 1 red and pink, 2 violet and yellow. It is flat pictures through one middle, each with two sides.
local function bloom(x, y, z, r, kind, turn)
  local p = part(BLOOM)
  local u0, u1 = (kind - 1) / 2 + 0.002, kind / 2 - 0.002
  for k = 0, 2 do
    local a = (turn or 0) + k * pi / 3
    local dx, dy = cos(a) * r, sin(a) * r
    for _, way in ipairs({ -1, 1 }) do
      quad(p, { x - dx, y - dy, z - r }, { x + dx, y + dy, z - r }, { x + dx, y + dy, z + r }, { x - dx, y - dy, z + r },
        { u0, 0 }, { u1, 0 }, { u1, 1 }, { u0, 1 }, -dy * way, dx * way, 0)
      p.normals[#p.normals] = { x = 0, y = 0, z = 1 } -- as bright as the top, whichever way it turns
    end
  end
  for _, way in ipairs({ -1, 1 }) do
    quad(p, { x - r, y - r, z }, { x + r, y - r, z }, { x + r, y + r, z }, { x - r, y + r, z }, { u0, 0 }, { u1, 0 }, { u1, 1 }, { u0, 1 }, 0, 0, way)
  end
end

-- A flag in the wind on a pole. which: 1 red and white, 2 chequered, 3 yellow and black, 4 blue and white
local function flag(f, off, along, z, tall, which, wide, high)
  local p, u0 = part(RACE), (which - 1) / 4 + 0.004
  local r = tall > 4 and 0.055 or 0.035
  tube(part(IRON), { point(f, off, along, z), point(f, off, along, z + tall) }, { r, r * 0.6 }, 5, f.nx, f.ny)
  local function edge(k)
    local t = k / 4
    return point(f, off + 0.16 * wide * sin(t * 5 + which) * t, along + 0.03 + wide * t, 0), z + tall - 0.04 - 0.1 * high * t, u0 + t * 0.242
  end
  for k = 1, 4 do
    local a, za, ua = edge(k - 1)
    local b, zb, ub = edge(k)
    for _, way in ipairs({ -1, 1 }) do
      quad(p, { a[1], a[2], za - high }, { b[1], b[2], zb - high }, { b[1], b[2], zb }, { a[1], a[2], za }, { ua, 0.378 }, { ub, 0.378 }, { ub, 0.497 }, { ua, 0.497 },
        f.nx * way, f.ny * way, 0)
    end
  end
end

-- A lantern on a curved arm. It hangs over the road.
local posts = {}
function posts.arm(f, w, steel)
  local way, off, z = w[2], onWall(f[w[1]])
  steel = part(steel)
  box(steel, f, off * way, 0, z, z + 0.5, 0.34, 0.34, PLAIN, 2, 0.24, 0.24)
  local points, r = { point(f, off * way, 0, z + 0.4), point(f, off * way, 0, z + 4.4) }, { 0.085, 0.06 }
  for k = 1, 5 do
    local a = pi * k / 5
    points[#points + 1] = point(f, (off - 0.55 + 0.55 * cos(a)) * way, 0, z + 4.4 + 0.75 * sin(a))
    r[#r + 1] = 0.045
  end
  tube(steel, points, r, 6, f.tx, f.ty)
  local x, top = (off - 1.1) * way, z + 4.4
  box(steel, f, x, 0, top - 0.12, top + 0.06, 0.5, 0.5, PLAIN, 3, 0.12, 0.12)
  box(part(GLASS), f, x, 0, top - 0.52, top - 0.12, 0.22, 0.22, { 0.5, 0.5 }, 1, 0.38, 0.38)
  local p = point(f, x, 0, top - 0.6)
  lamps[#lamps + 1] = p
end

-- Three strong lamps on a tall mast at a race track
function posts.flood(f, w, steel)
  local way, off, z = w[2], onWall(f[w[1]])
  local iron, glass = part(IRON), part(GLASS)
  box(iron, f, off * way, 0, z, z + 0.4, 0.36, 0.36, PLAIN, 2, 0.24, 0.24)
  tube(iron, { point(f, off * way, 0, z + 0.3), point(f, off * way, 0, z + 7), point(f, (off - 0.5) * way, 0, z + 7.9) }, { 0.11, 0.08, 0.07 }, 6, f.tx, f.ty)
  beam(iron, point(f, (off - 0.5) * way, -1.15, z + 7.9), point(f, (off - 0.5) * way, 1.15, z + 7.9), 0.1, 0.1, PLAIN, 3)
  for k = -1, 1 do -- each looks down on the road
    local a, b = point(f, (off - 0.4) * way, k * 0.8, z + 8.05), point(f, (off - 0.68) * way, k * 0.8, z + 7.72)
    beam(iron, a, b, 0.62, 0.5, PLAIN, 3)
    beam(glass, b, point(f, (off - 0.72) * way, k * 0.8, z + 7.675), 0.5, 0.4, { 0.5, 0.5 }, 3)
  end
  lamps[#lamps + 1] = point(f, (off - 1) * way, 0, z + 7.5)
end

-- A slim mast that ends in a flat lamp
function posts.slim(f, w, steel)
  local way, off, z = w[2], onWall(f[w[1]])
  local p = part(steel)
  local points, r = { point(f, off * way, 0, z - 0.1), point(f, off * way, 0, z + 5.6) }, { 0.12, 0.07 }
  for k = 1, 4 do
    local a = pi / 2 * k / 4
    points[#points + 1] = point(f, (off - 0.9 * (1 - cos(a))) * way, 0, z + 5.6 + 0.9 * sin(a))
    r[#r + 1] = 0.06
  end
  tube(p, points, r, 6, f.tx, f.ty)
  local top = z + 6.5
  beam(p, point(f, (off - 0.8) * way, 0, top), point(f, (off - 2.3) * way, 0, top + 0.05), 0.3, 0.09, PLAIN, 3)
  beam(part(GLASS), point(f, (off - 1.2) * way, 0, top - 0.05), point(f, (off - 2.2) * way, 0, top - 0.015), 0.2, 0.05, { 0.5, 0.5 }, 3)
  lamps[#lamps + 1] = point(f, (off - 1.7) * way, 0, top - 0.2)
end

-- An old street lantern with two baskets of flowers
function posts.lantern(f, w, steel)
  local way, off, z = w[2], onWall(f[w[1]])
  local iron, x = part(IRON), off * way
  z = z + 0.28 -- it stands on a post of the wall
  tube(iron, { point(f, x, 0, z), point(f, x, 0, z + 0.12), point(f, x, 0, z + 0.3), point(f, x, 0, z + 0.7), point(f, x, 0, z + 0.78), point(f, x, 0, z + 3.3) },
    { 0.2, 0.17, 0.09, 0.075, 0.1, 0.05 }, 8, f.nx, f.ny)
  beam(iron, point(f, x, -0.75, z + 2.65), point(f, x, 0.75, z + 2.65), 0.045, 0.045, PLAIN, 3)
  for _, d in ipairs({ -0.68, 0.68 }) do
    local q = point(f, x, d, z + 2.1)
    beam(iron, q, point(f, x, d, z + 2.65), 0.02, 0.02, PLAIN)
    bloom(q[1], q[2], q[3], 0.42, d < 0 and 1 or 2, f.s)
  end
  box(iron, f, x, 0, z + 3.3, z + 3.36, 0.26, 0.26, PLAIN, 3)
  box(part(GLASS), f, x, 0, z + 3.36, z + 3.86, 0.22, 0.22, { 0.5, 0.5 }, 0, 0.42, 0.42)
  box(iron, f, x, 0, z + 3.86, z + 4.12, 0.54, 0.54, PLAIN, 1, 0.1, 0.1)
  box(iron, f, x, 0, z + 4.12, z + 4.3, 0.05, 0.05, PLAIN, 2)
  lamps[#lamps + 1] = point(f, x - 0.5 * way, 0, z + 3.2)
end

-- The stone post at each corner of the bridge, where the cables end
local function pylon(f, w, rise)
  local e, way = f[w[1]], w[2]
  local stone, z = part(STONE), f.flat
  local foot = max(e.ground - 1, z - 6)
  local off = e.plane * way
  box(stone, f, off, 0, foot, z + rise + 0.5, 1.5, 1.7, SMOOTH)
  box(stone, f, off, 0, z + rise + 0.5, z + rise + 0.75, 1.9, 2.1, SMOOTH, 3)
  box(stone, f, off, 0, z + rise + 0.75, z + rise + 1.35, 1.1, 1.3, SMOOTH, 2, 0.8, 0.8)
  box(part(GLASS), f, off, 0, z + rise + 1.35, z + rise + 1.7, 0.35, 0.35, { 0.5, 0.5 }, 3, 0.6, 0.6)
  box(part(GLASS), f, off, 0, z + rise + 1.7, z + rise + 2.05, 0.6, 0.6, { 0.5, 0.5 }, 2, 0.3, 0.3)
  lamps[#lamps + 1] = point(f, off - 1.4 * way, 0, z + rise + 1.7)
end

-- A tower: two legs that get thinner step by step, arched beams between them, crosses under the deck
local STAGES = { { 0, 0.42, 2.1, 3.1 }, { 0.42, 0.72, 1.8, 2.6 }, { 0.72, 1, 1.5, 2.1 } } -- from, to (shares of the height), wide, deep
local function tower(f, high, steel)
  local z = f.flat
  local l, r = f.left.plane, -f.right.plane
  local stone = part(STONE)
  for _, w in ipairs(SIDES) do
    local e = f[w[1]]
    local off = e.plane * w[2]
    local foot = min(e.ground, z - 1) - 3
    if z - e.ground > 7 then -- a block of stone on the ground
      box(stone, f, off, 0, foot, e.ground + 1.6, 4.2, 5.4, SMOOTH)
      box(stone, f, off, 0, e.ground + 1.6, e.ground + 2.3, 4.2, 5.4, SMOOTH, 2, 3, 4)
    end
    box(steel, f, off, 0, foot, z - 0.4, 2.3, 3.4)
    box(steel, f, off, 0, z - 0.4, z + 0.1, 2.6, 3.7, PLAIN, 3)
    for _, s in ipairs(STAGES) do
      local z0, z1 = z + high * s[1], z + high * s[2]
      box(steel, f, off, 0, z0, z1, s[3], s[4])
      box(steel, f, off, 0, z1 - 0.5, z1, s[3] + 0.3, s[4] + 0.3, PLAIN, 3)
      -- slim ribs, so the leg does not look like a plank
      for _, way in ipairs({ -1, 1 }) do
        box(steel, f, off, way * (s[4] / 2 + 0.08), z0, z1 - 0.5, s[3] * 0.42, 0.16, PLAIN)
        box(steel, f, off + way * (s[3] / 2 + 0.08), 0, z0, z1 - 0.5, 0.16, s[4] * 0.42, PLAIN)
      end
    end
    box(steel, f, off, 0, z + high, z + high + 0.9, 1.3, 1.8, PLAIN, 0, 0.7, 0.9)
    box(steel, f, off, 0, z + high + 0.9, z + high + 1.5, 0.5, 0.6, PLAIN, 2, 0.2, 0.2)
    box(part(BEACON), f, off, 0, z + high + 1.5, z + high + 1.95, 0.32, 0.32, { 0.5, 0.5 }, 2, 0.2, 0.2)
    emit()
    steel = part(steel.material)
    stone = part(STONE)
  end

  -- beams over the road, the lowest well above any truck. Their corners are round.
  local first = max(8, high * 0.36)
  local levels = { { first, 2 }, { blend(first, high, 0.42), 1.6 }, { blend(first, high, 0.74), 1.4 }, { high - 1, 1.6 } }
  for i, v in ipairs(levels) do
    local h, tall = v[1], v[2]
    local wide, deep = 1.5, 1.6 -- of the leg at this height
    for _, s in ipairs(STAGES) do
      if h <= high * s[2] + 0.01 and h >= high * s[1] then wide, deep = s[3], s[4] * 0.62 end
    end
    beam(steel, point(f, l - wide / 2 + 0.1, 0, z + h), point(f, r + wide / 2 - 0.1, 0, z + h), deep, tall, nil)
    beam(steel, point(f, l - wide / 2 + 0.1, 0, z + h + tall / 2), point(f, r + wide / 2 - 0.1, 0, z + h + tall / 2), deep + 0.3, 0.22, PLAIN)
    local round = i == 1 and 2.6 or 1.7
    for _, c in ipairs({ { l - wide / 2 + 0.05, -1 }, { r + wide / 2 - 0.05, 1 } }) do
      local under = z + h - tall / 2 + 0.02
      local arc = {}
      for k = 0, 5 do
        local a = pi / 2 * k / 5
        arc[k] = { c[1] + c[2] * round * (1 - sin(a)), under - round * (1 - cos(a)) }
      end
      for k = 1, 5 do
        local p, q, d = arc[k - 1], arc[k], deep * 0.4
        for _, way in ipairs({ -1, 1 }) do
          quad(steel, point(f, c[1], way * d, under), point(f, p[1], way * d, p[2]), point(f, q[1], way * d, q[2]), point(f, c[1], way * d, (under + q[2]) / 2),
            PLAIN, PLAIN, PLAIN, PLAIN, f.tx * way, f.ty * way, 0)
        end
        quad(steel, point(f, p[1], -d, p[2]), point(f, p[1], d, p[2]), point(f, q[1], d, q[2]), point(f, q[1], -d, q[2]), PLAIN, PLAIN, PLAIN, PLAIN,
          f.nx * c[2], f.ny * c[2], -1)
      end
    end
  end

  -- under the deck
  local deepest = z - max(f.left.ground, f.right.ground)
  local top = -TRUSS - 1.4
  if deepest > 6 then beam(steel, point(f, l, 0, z + top), point(f, r, 0, z + top), 2, 1.6) end
  local n = floor((deepest + top - 2) / 15 + 0.5)
  for k = 1, n do
    local z0, z1 = z + top - (deepest + top - 2) * (k - 1) / n, z + top - (deepest + top - 2) * k / n
    beam(steel, point(f, l, 0, z0), point(f, r, 0, z1), 0.7, 0.7)
    beam(steel, point(f, r, 0, z0), point(f, l, 0, z1), 0.7, 0.7)
    beam(steel, point(f, l, 0, z1), point(f, r, 0, z1), 1.4, 1.1)
  end
  emit()
end

-- Frames near the places `spots`, metres from the start, but not with a leg on a road that runs under the bridge.
-- f.free: nothing is in the way there
local TRIES = { 0, 8, -8, 16, -16, 24, -24 }
local function place(b, spots, tries)
  local out = {}
  for i, s in ipairs(spots) do
    local t = { s = s, spots = {} }
    for k, d in ipairs(tries or TRIES) do
      local f = frameAt(b.list, max(10, min(b.length - 10, t.s + d)))
      -- a leg must not stand in a rock wall beside the deck either
      local bad = (f.left.ground > f.z + 1 and 1 or 0) + (f.right.ground > f.z + 1 and 1 or 0)
      t.spots[k] = { f = f, bad = bad, l = point(f, f.left.plane, 0, 0), r = point(f, -f.right.plane, 0, 0) }
    end
    out[i] = t
  end
  if #out == 0 then return out end
  for _, road in ipairs(util.objectsOf('DecalRoad')) do
    if (tonumber(util.field(road, 'drivability')) or 0) > 0 then
      util.walkRoad(road, 4, function(x, y, half)
        for _, t in ipairs(out) do
          for _, p in ipairs(t.spots) do
            local d = min((p.l[1] - x) ^ 2 + (p.l[2] - y) ^ 2, (p.r[1] - x) ^ 2 + (p.r[2] - y) ^ 2)
            if d < (half + 2.5) ^ 2 then p.bad = p.bad + 0.1 end
          end
        end
      end)
      pace()
    end
  end
  for i, t in ipairs(out) do
    local best = t.spots[1]
    for _, p in ipairs(t.spots) do if p.bad < best.bad then best = p end end
    out[i] = best.f
    best.f.free = best.bad == 0
  end
  return out
end

-- `n` places, each in the middle of its share of the bridge, or n - 1 between the shares
local function shares(b, n, between)
  local out = {}
  for i = 1, between and n - 1 or n do out[i] = (between and i or i - 0.5) * b.length / n end
  return out
end

-- From one hanger to the next -------------------------------------------------------------------------
-- f and g are the frames at both, k counts them from 0 and c holds what the design prepared, see DESIGNS

-- The floor beam, the walkway outside the wall and the girder at its edge
local function on(q, w, off, z) return point(q, off * w[2], 0, q.flat + z) end
local function ledge(f, g, w, steel)
  local e, h = f[w[1]], g[w[1]]
  beam(steel, on(f, w, e.out - 0.2, -0.45), on(f, w, e.plane + 0.2, -0.45), 0.35, 0.4, PLAIN, 3)
  local a, c = max(e.out + 0.06, e.plane - 1.5), max(h.out + 0.06, h.plane - 1.5)
  for _, z in ipairs({ -0.2, -0.26 }) do
    quad(steel, on(f, w, a, z), on(f, w, e.plane, z), on(g, w, h.plane, z), on(g, w, c, z), PLAIN, PLAIN, PLAIN, PLAIN, 0, 0, z == -0.2 and 1 or -1)
  end
  beam(steel, on(f, w, e.plane, -0.2), on(g, w, h.plane, -0.2), 0.36, 0.42)
end

-- A small lamp that only glows
local function bulb(q, size)
  box(part(GLASS), { x = q[1], y = q[2], nx = 1, ny = 0, tx = 0, ty = 1 }, 0, 0, q[3] - size, q[3], size, size, { 0.5, 0.5 }, 3)
end

-- 1: the red suspension bridge ------------------------------------------------------------------------

local CABLE = 2.6 -- metres of the cables above the deck at their lowest

local function cables(b)
  if b.length < 90 then return {} end
  local n = max(1, floor(b.length / 170 + 0.5))
  local towers = place(b, shares(b, n))
  local high = max(16, min(44, b.length / n * 0.18))
  -- height of the cables above the deck: lowest at both ends and half way between two towers
  local function sag(s)
    for i, t in ipairs(towers) do
      local before = i == 1 and 0 or (towers[i - 1].s + t.s) / 2
      local after = i == #towers and b.length or (towers[i + 1].s + t.s) / 2
      if s >= before - 0.01 and s <= after + 0.01 then
        local u = s < t.s and (t.s - s) / (t.s - before) or (s - t.s) / (after - t.s)
        return CABLE + (high - CABLE) * (1 - min(1, u)) ^ 2
      end
    end
    return CABLE
  end
  return { towers = towers, high = high, sag = sag, next = 1, keep = towers }
end

local function hang(b, c, k, n, f, g, look)
  if not c.towers then return end
  local steel, sag = part(look.steel), c.sag
  for _, w in ipairs(SIDES) do
    local e, h = f[w[1]], g[w[1]]
    -- the cable, in three pieces from hanger to hanger
    local points, cut = {}, { f.s }
    for j = 1, 3 do cut[#cut + 1] = blend(f.s, g.s, j / 3) end
    for _, t in ipairs(c.towers) do if t.s > f.s + 0.05 and t.s < g.s - 0.05 then cut[#cut + 1] = t.s end end
    table.sort(cut)
    for _, s in ipairs(cut) do
      local t = (s - f.s) / (g.s - f.s)
      local p, q = on(f, w, e.plane, 0), on(g, w, h.plane, 0)
      points[#points + 1] = { blend(p[1], q[1], t), blend(p[2], q[2], t), blend(p[3], q[3], t) + sag(s) }
    end
    tube(steel, points, 0.21, 8, f.nx, f.ny)
    ledge(f, g, w, steel)
    if k > 0 then
      beam(steel, on(f, w, e.plane, -0.2), on(f, w, e.plane, sag(f.s)), 0.09, 0.09, PLAIN) -- the hanger
      bulb(on(f, w, e.plane, sag(f.s) + 0.42), 0.2)
    end
    -- the truss, where there is room for it
    if f.flat - e.ground > 1.2 or g.flat - h.ground > 1.2 then
      beam(steel, on(f, w, e.plane, -TRUSS), on(g, w, h.plane, -TRUSS), 0.36, 0.42)
      beam(steel, on(f, w, e.plane, -TRUSS), on(f, w, e.plane, -0.3), 0.26, 0.26, PLAIN)
      local up = k % 2 == 0
      beam(steel, on(f, w, e.plane, up and -TRUSS or -0.3), on(g, w, h.plane, up and -0.3 or -TRUSS), 0.24, 0.3, PLAIN)
    end
    if k == 0 then pylon(frameAt(b.list, 0.8), w, CABLE) end
    if k == n - 1 then pylon(frameAt(b.list, b.length - 0.8), w, CABLE) end
    if k == 1 or k == n - 1 then flag(f, e.plane * w[2], 0, f.flat - 0.2, 8.5, w[2] == 1 and 1 or 4, 2.4, 1.5) end
  end
  emit()
  while c.towers[c.next] and c.towers[c.next].s < g.s do
    tower(c.towers[c.next], c.high + 0.3, part(look.steel))
    c.next = c.next + 1
  end
end

-- 2: the race track -----------------------------------------------------------------------------------

local GATE = 6.4 -- metres between the road and a gate over it

-- A gate over the road. start: a chequered board with the lamps of the start and flags on top, else a board of lights with arrows
local function gate(f, start, look)
  local red, iron = part(look.steel), part(IRON)
  local l, r = f.left.plane - 0.4, -f.right.plane + 0.4
  local z, tall = f.flat + GATE, start and 1.7 or 1.3
  for _, w in ipairs(SIDES) do
    local e = f[w[1]]
    local off = (e.plane - 0.4) * w[2]
    beam(red, on(f, w, e.out - 0.2, -0.5), on(f, w, e.plane + 0.1, -0.5), 1.1, 0.5, PLAIN, 3)
    box(red, f, off, 0, f.flat - 0.75, f.flat + 0.05, 1, 1.3, PLAIN, 3)
    box(red, f, off, 0, f.flat + 0.05, z + tall + 0.1, 0.62, 0.8)
    for _, way in ipairs({ -1, 1 }) do -- a corner between the leg and the board
      beam(red, point(f, off, way * 0.28, z - 1.4), point(f, off - 1.4 * w[2], way * 0.28, z), 0.12, 0.16, PLAIN)
    end
  end
  local wide = l - r
  for _, h in ipairs({ -0.1, tall + 0.1 }) do beam(red, point(f, l + 0.3, 0, z + h), point(f, r - 0.3, 0, z + h), 0.95, 0.24, PLAIN, 3) end
  if start then
    local u = wide / tall / 4
    for _, way in ipairs({ -1, 1 }) do
      quad(part(RACE), point(f, l, way * 0.4, z), point(f, r, way * 0.4, z), point(f, r, way * 0.4, z + tall), point(f, l, way * 0.4, z + tall),
        { 0, 0.127 }, { u, 0.127 }, { u, 0.248 }, { 0, 0.248 }, f.tx * way, f.ty * way, 0)
    end
    for k = -2, 2 do -- the lamps of the start
      local off = (l + r) / 2 + k * 0.75
      box(iron, f, off, 0, z - 1.15, z - 0.2, 0.55, 0.4, PLAIN, 1)
      for _, h in ipairs({ 0.62, 1.02 }) do box(part(BEACON), f, off, 0, z - h - 0.13, z - h + 0.13, 0.26, 0.52, { 0.5, 0.5 }, 3) end
    end
    local flags = max(2, floor(wide / 2.6))
    for k = 0, flags - 1 do flag(f, r + 0.4 + (wide - 0.8) * k / (flags - 1), 0, z + tall + 0.2, 2.2, k % 4 + 1, 1.5, 0.95) end
  else
    -- square tiles, each with one arrow that points straight on
    local n = max(1, floor(wide / tall))
    local size = wide / n
    for k = 0, n - 1 do
      local a, c = r + k * size, r + (k + 1) * size
      for _, way in ipairs({ -1, 1 }) do
        quad(part(BOARD), point(f, a, way * 0.4, z), point(f, c, way * 0.4, z), point(f, c, way * 0.4, z + tall), point(f, a, way * 0.4, z + tall),
          { 0.2, 0.25 }, { 0.2, 0.375 }, { 0.45, 0.375 }, { 0.45, 0.25 }, f.tx * way, f.ty * way, 0)
      end
    end
  end
end

local function gates(b)
  local n = max(1, floor(b.length / 85 + 0.5))
  local at = shares(b, n)
  local out = { count = #at, at = {}, keep = {} }
  for i, s in ipairs(at) do
    -- the first over the road is where the race starts, or the one in the middle of a short bridge
    out.keep[i] = frameAt(b.list, s)
    out.at[i] = { s = s, start = i == 1 or i == n }
  end
  out.next = 1
  return out
end

local function race(b, c, k, n, f, g, look)
  for _, w in ipairs(SIDES) do
    local e = f[w[1]]
    if e.tall > 0 and k % 2 == 1 then -- flags along the fence, each side with its own colours
      local off, z = onWall(e)
      flag(f, (off + 0.2) * w[2], 0, z - 0.1, 4.6, (floor(k / 2) + (w[2] == 1 and 0 or 2)) % 4 + 1, 1.5, 0.95)
    end
  end
  local p = c.at[c.next]
  if p and p.s < g.s then
    emit()
    gate(frameAt(b.list, p.s), p.start, look)
    c.next = c.next + 1
  end
end

-- 3: the white arches ---------------------------------------------------------------------------------

local LEAN = 0.13 -- the arches lean over the road, metres for each metre of height

local function arches(b)
  if b.length < 36 then return {} end
  local n = max(1, floor(b.length / 130 + 0.4))
  local feet = place(b, shares(b, n, true))
  local cut = { 0 }
  for _, f in ipairs(feet) do cut[#cut + 1] = f.s end
  cut[#cut + 1] = b.length
  -- height of the arch over the deck, negative at its feet
  local function rise(s)
    for i = 2, #cut do
      if s <= cut[i] or i == #cut then
        local w = cut[i] - cut[i - 1]
        local t = max(0, min(1, (s - cut[i - 1]) / w))
        return -0.7 + (max(7, min(32, w * 0.21)) + 0.7) * 4 * t * (1 - t), i
      end
    end
  end
  return { feet = feet, cut = cut, rise = rise, next = 1, count = n, keep = {} }
end

-- What an arch stands on
local function foot(b, f, down)
  local stone = part(STONE)
  for _, w in ipairs(SIDES) do
    local e, z = f[w[1]], f.flat
    local off = e.plane * w[2]
    box(stone, f, off, 0, z - 1.7, z - 0.1, 1.5, 3.4, SMOOTH, 3, 1.5, 2.6)
    beam(stone, on(f, w, e.out - 0.3, -1), on(f, w, e.plane, -1), 2, 1.2, SMOOTH)
    if down and z - e.ground < 90 then box(stone, f, off, 0, min(e.ground, z - 2) - 2, z - 1.7, 1.9, 3.6, SMOOTH, 0, 1.2, 2) end
  end
  if down and min(f.flat - f.left.ground, f.flat - f.right.ground) > 7 then
    beam(stone, point(f, f.left.plane, 0, f.flat - 2.6), point(f, -f.right.plane, 0, f.flat - 2.6), 1.6, 1.4, SMOOTH)
  end
end

local function trough(f, w, kind)
  local e = f[w[1]]
  local _, z = onWall(e)
  local x = e.out + 0.34
  box(part(WHITE), f, x * w[2], 0, z - 0.42, z - 0.1, 0.3, 1.9, PLAIN, 3, 0.4, 2)
  for k = -1, 1 do
    local q = point(f, x * w[2], k * 0.62, z + 0.12)
    bloom(q[1], q[2], q[3], 0.44, k == 0 and 3 - kind or kind, f.s + k)
  end
end

local function arch(b, c, k, n, f, g, look)
  local steel = part(look.steel)
  for _, w in ipairs(SIDES) do ledge(f, g, w, steel) end
  if k % 2 == 1 then
    for _, w in ipairs(SIDES) do if f[w[1]].tall > 0 then trough(f, w, k % 4 == 1 and 1 or 2) end end
  end
  if not c.rise then return end
  local function top(w, s)
    local q = frameAt(b.list, max(0, min(b.length, s)))
    local h = c.rise(s)
    return point(q, (q[w[1]].plane - LEAN * max(0, h)) * w[2], 0, q.flat + h), h
  end
  for _, w in ipairs(SIDES) do
    -- the rib, thick at the feet. Where two arches meet it is cut in two.
    local cut = { f.s }
    for j = 1, 3 do cut[#cut + 1] = blend(f.s, g.s, j / 3) end
    for i = 2, #c.cut - 1 do if c.cut[i] > f.s + 0.05 and c.cut[i] < g.s - 0.05 then cut[#cut + 1] = c.cut[i] end end
    table.sort(cut)
    for j = 2, #cut do
      local s0, s1 = cut[j - 1], cut[j]
      local _, i = c.rise((s0 + s1) / 2)
      local lo, hi = c.cut[i - 1], c.cut[i]
      local points, r = { top(w, s0), nil }, {}
      points = { points[1], (top(w, s1)) }
      -- neighbours on the same arch give both ends the direction of the curve
      if s0 - 1 > lo then points.before = top(w, s0 - 1) end
      if s1 + 1 < hi then points.after = top(w, s1 + 1) end
      for q, s in ipairs({ s0, s1 }) do r[q] = 0.36 + 0.26 * abs(2 * (s - lo) / (hi - lo) - 1) ^ 2 end
      tube(steel, points, r, 10, f.nx, f.ny)
    end
    if k > 0 then
      -- the hangers cross each other like a net
      local here, i = select(2, top(w, f.s)), select(2, c.rise(f.s))
      for _, d in ipairs({ -5, 5 }) do
        local q, h = top(w, f.s + d)
        if h > 1.5 and select(2, c.rise(f.s + d)) == i then beam(steel, on(f, w, f[w[1]].plane, -0.1), q, 0.07, 0.07, PLAIN) end
      end
      if here > 0.5 then -- lights along the inner side
        local q = top(w, f.s)
        bulb({ q[1] - f.nx * w[2] * 0.5, q[2] - f.ny * w[2] * 0.5, q[3] + 0.08 }, 0.17)
      end
    end
  end
  emit()
  steel = part(look.steel)
  if k > 0 and k % 2 == 0 then
    local p, h = top(SIDES[1], f.s)
    if h > 8.5 then tube(steel, { p, (top(SIDES[2], f.s)) }, 0.2, 8, f.tx, f.ty) end
  end
  if k == 0 then foot(b, frameAt(b.list, 0.2), false) end
  if k == n - 1 then foot(b, frameAt(b.list, b.length - 0.2), false) end
  local p = c.feet[c.next]
  if p and p.s < g.s then
    foot(b, p, p.free)
    c.next = c.next + 1
  end
end

-- 4: the old bridge of stone --------------------------------------------------------------------------

local PIER, ARCH = 2.4, 12 -- metres along the bridge, and pieces of one arch

-- A round thing from its outline: { radius, height } from below
local function turned(p, f, off, z, outline, sides, uv)
  local points, r = {}, {}
  for i, o in ipairs(outline) do points[i], r[i] = point(f, off, 0, z + o[2]), o[1] end
  tube(p, points, r, sides, f.nx, f.ny, uv)
end

local URN = { { 0.17, 0 }, { 0.13, 0.08 }, { 0.09, 0.2 }, { 0.26, 0.34 }, { 0.34, 0.5 }, { 0.33, 0.66 }, { 0.4, 0.72 }, { 0.3, 0.74 } }
local BALL = { { 0.12, 0 }, { 0.1, 0.07 }, { 0.2, 0.13 }, { 0.26, 0.22 }, { 0.28, 0.33 }, { 0.26, 0.44 }, { 0.17, 0.55 }, { 0.02, 0.6 } }

local function town(b, c, k, n, f, g, look)
  for _, w in ipairs(SIDES) do
    local e, way = f[w[1]], w[2]
    if e.tall > 0 then
      local _, z = onWall(e)
      -- flat with the wall on the side of the road, a car that slides along it must not get caught
      local stone, wide, off = part(STONE), e.out - e.edge + 0.35, (e.out + e.edge + 0.15) / 2
      -- a post in the balustrade
      box(stone, f, off * way, 0, e.z - 0.05, z + 0.12, wide, 0.62, SMOOTH)
      box(stone, f, off * way, 0, z + 0.12, z + 0.28, wide + 0.1, 0.8, SMOOTH, 3)
      if k > 0 and k % LAMP_EVERY == 0 then
        turned(stone, f, off * way, z + 0.28, URN, 10, SMOOTH)
        local q = point(f, off * way, 0, z + 1.2)
        bloom(q[1], q[2], q[3], 0.52, k % (2 * LAMP_EVERY) == 0 and 1 or 2, f.s)
      elseif k % LAMP_EVERY ~= 2 and k > 0 then
        turned(stone, f, off * way, z + 0.28, BALL, 10, SMOOTH)
      end
    end
    if k == 0 then pylon(frameAt(b.list, 0.8), w, 2.4, true) end
    if k == n - 1 then pylon(frameAt(b.list, b.length - 0.8), w, 2.4, true) end
  end
end

-- Arches of stone under the bridge, from pier to pier. They hide what the old one stands on.
local function arcade(b)
  local n = max(1, floor(b.length / max(15, min(26, b.height * 0.8)) + 0.5))
  local piers = place(b, shares(b, n, true), { 0, 3, -3, 6, -6 })
  local cut = { { s = 0, f = frameAt(b.list, 0) } }
  for _, f in ipairs(piers) do cut[#cut + 1] = { s = f.s, f = f, pier = true } end
  cut[#cut + 1] = { s = b.length, f = frameAt(b.list, b.length) }
  local out = 0.12 -- metres outside the wall
  local function low(f) return max(f.left.ground, f.right.ground) end
  local count = 0
  for i = 1, #cut - 1 do
    local p, q = cut[i], cut[i + 1]
    local s0, s1 = p.s + (p.pier and PIER / 2 or 0), q.s - (q.pier and PIER / 2 or 0)
    local mid = frameAt(b.list, (s0 + s1) / 2)
    local depth = mid.flat - low(mid)
    if i == 1 or floor(q.s / CHUNK) ~= floor(p.s / CHUNK) then
      emit(true)
      origin = { mid.x, mid.y, mid.z }
    end
    local open = depth > 1.7 and s1 - s0 > 4
    local crown = min(1.5, depth * 0.4)
    local rise = open and min((s1 - s0) / 2, max(depth * 0.35, depth - crown - 5)) or 0
    local edges = {}
    for k = 0, ARCH do
      local a = pi * k / ARCH
      local f = frameAt(b.list, blend(s0, s1, (1 - cos(a)) / 2))
      edges[k] = { f = f, z = open and f.flat - crown - rise * (1 - sin(a)) or nil }
    end
    for k = 1, ARCH do
      local a, c = edges[k - 1], edges[k]
      local f, g = a.f, c.f
      for _, w in ipairs(SIDES) do
        local e, h, way = f[w[1]], g[w[1]], w[2]
        local ox, oy = f.nx * way, f.ny * way
        local za, zc = a.z or e.ground - 1.5, c.z or h.ground - 1.5
        local ta, tc = f.flat - 0.5, g.flat - 0.5
        local function at(fr, side, more, z) return point(fr, (side.out + out + more) * way, 0, z) end
        if za < ta or zc < tc then
          quad(part(BLOCK), at(f, e, 0, min(za, ta)), at(g, h, 0, min(zc, tc)), at(g, h, 0, tc), at(f, e, 0, ta),
            { f.s / 4, min(za, ta) / 4 }, { g.s / 4, min(zc, tc) / 4 }, { g.s / 4, tc / 4 }, { f.s / 4, ta / 4 }, ox, oy, 0)
        end
        if open then -- a ring of pale stones round the opening
          local r0, r1 = min(ta, a.z + 0.55), min(tc, c.z + 0.55)
          quad(part(STONE), at(f, e, 0.1, a.z - 0.03), at(g, h, 0.1, c.z - 0.03), at(g, h, 0.1, r1), at(f, e, 0.1, r0), SMOOTH, SMOOTH, SMOOTH, SMOOTH, ox, oy, 0)
          quad(part(STONE), at(f, e, 0.1, r0), at(g, h, 0.1, r1), at(g, h, 0, r1), at(f, e, 0, r0), SMOOTH, SMOOTH, SMOOTH, SMOOTH, 0, 0, 1)
        end
        beam(part(STONE), at(f, e, 0.05, ta - 0.05), at(g, h, 0.05, tc - 0.05), 0.42, 0.34, SMOOTH)
      end
      if open then
        local function at(fr, side, way, z) return point(fr, (side.out + out + 0.1) * way, 0, z) end
        local wide = (f.left.out + f.right.out) / 4
        quad(part(BLOCK), at(f, f.left, 1, a.z), at(f, f.right, -1, a.z), at(g, g.right, -1, c.z), at(g, g.left, 1, c.z),
          { 0, f.s / 4 }, { wide, f.s / 4 }, { wide, g.s / 4 }, { 0, g.s / 4 }, 0, 0, -1)
      end
    end
    if open then
      count = count + 1
      for _, w in ipairs(SIDES) do -- the stone in the middle of the ring
        local x = (mid[w[1]].out + out + 0.1) * w[2]
        box(part(STONE), mid, x, 0, mid.flat - crown - 0.12, mid.flat - crown + 0.75, 0.3, 0.55, SMOOTH, 3, 0.34, 0.8)
      end
    end
    q.z = min(q.z or huge, open and q.f.flat - crown - rise or q.f.flat - 0.5)
    p.z = min(p.z or huge, open and p.f.flat - crown - rise or p.f.flat - 0.5)
    if p.pier then
      local f = p.f
      local l, r = f.left.out + out + 0.3, f.right.out + out + 0.3
      local off, wide = (l - r) / 2, l + r
      local ground = min(f.left.ground, f.right.ground) - 2
      box(part(BLOCK), f, off, 0, p.z, f.flat - 0.6, wide - 0.2, PIER + 0.1)
      box(part(STONE), f, off, 0, p.z - 0.35, p.z + 0.05, wide + 0.5, PIER + 0.8, SMOOTH, 3)
      if f.free and ground < p.z - 0.4 then
        local more = 1 + 0.018 * (p.z - ground)
        box(part(BLOCK), f, off, 0, ground, p.z - 0.3, wide * more, PIER * more, nil, 0, wide, PIER)
      else -- a road runs here: the arches end in the air, on a bracket
        box(part(STONE), f, off, 0, p.z - 1.3, p.z - 0.35, wide - 1, PIER * 0.3, SMOOTH, 1, wide, PIER)
      end
    end
    emit()
  end
  emit(true)
  return count
end

-- The designs. road: its material. inner, outer, cap, foot: the skins of the walls, see `face` in deck(). rail: what runs on top of them.
-- wall: metres it is high at least. lamp: one of `posts`. begin(b): prepares it, with `keep` = where no lamp may stand. panel: builds from
-- one hanger to the next. finish(b): after that, gives the number of arches
local PALE = { STONE, 0.36, 0.6, 2 }
local DESIGNS = {
  { road = 'road', steel = RED, rail = 'hand', lamp = 'arm', begin = cables, panel = hang,
    inner = { STONE, -0.24, 0.24, 2 }, outer = { STONE, -0.24, 0.24, 2 }, cap = { STONE, 0.4, 0.6, 2 } },
  { road = 'race_road', steel = RED, rail = 'fence', lamp = 'flood', begin = gates, panel = race, wall = 0.95,
    inner = { RACE, 0.001, 0.124, 4.4 }, outer = { RACE, 0.127, 0.248, 7.6 }, cap = { RED, 0.5, 0.5, 1e9 } },
  { road = 'lane', steel = WHITE, rail = 'slim', lamp = 'slim', begin = arches, panel = arch,
    inner = { WHITE, 0.5, 0.5, 1e9 }, outer = { WHITE, 0.5, 0.5, 1e9 }, cap = { WHITE, 0.5, 0.5, 1e9 } },
  { road = 'street', steel = IRON, lamp = 'lantern', begin = function() return {} end, panel = town, finish = arcade, wall = 0.95,
    inner = { BALUSTRADE, 0, 1, 2 }, outer = { BALUSTRADE, 0, 1, 2 }, foot = PALE, cap = PALE },
}

local function build(b, look)
  local list = b.list
  for i, s in ipairs(list) do
    s.first, s.last = i == 1, i == #list
    for _, w in ipairs(SIDES) do
      local e = s[w[1]]
      e.starts = e.wall > 0 and i > 1 and list[i - 1][w[1]].wall == 0
      e.ends = e.wall > 0 and i < #list and list[i + 1][w[1]].wall == 0
      e.tall = e.wall > 0 and max(e.wall, look.wall or 0) or 0
    end
  end
  local c = look.begin(b)
  local n = max(2, floor(b.length / 8 + 0.5))
  local panel = b.length / n
  local frames = {}
  for k = 0, n do frames[k] = frameAt(list, min(b.length, k * panel)) end
  local i, count = 1, 0
  for k = 0, n - 1 do
    local f, g = frames[k], frames[k + 1]
    if not origin or floor(f.s / CHUNK) ~= floor((f.s - panel) / CHUNK) then
      emit(true)
      origin = { f.x, f.y, f.z }
    end
    while i < #list and list[i].s < g.s - 0.001 do
      deck(list[i], list[i + 1], b.lift, look)
      i = i + 1
    end
    emit()
    if k % LAMP_EVERY == 2 then
      local near = false
      for _, t in ipairs(c.keep or {}) do near = near or abs(t.s - f.s) < 5 end
      for _, w in ipairs(SIDES) do
        if not near and f[w[1]].wall > 0 then posts[look.lamp](f, w, look.steel) count = count + 1 end
      end
    end
    look.panel(b, c, k, n, f, g, look)
    emit()
  end
  emit(true)
  local stones = look.finish and look.finish(b) or 0
  be:reloadCollision() -- the wheels run on the new road, and a tower is solid
  M.info = { length = floor(b.length + 0.5), height = floor(b.height + 0.5), towers = c.towers and #c.towers or 0,
    arches = c.rise and c.count or stones, gates = c.at and c.count or 0, lamps = count }
  log('I', 'endlessSummer', string.format('bridge: %d m long, up to %d m high, %d sections, %d meshes, %d towers, %d arches, %d gates, %d lamps, lift %.3f',
    M.info.length, M.info.height, #list, meshes, M.info.towers, M.info.arches, M.info.gates, count, b.lift))
end

-- lamps at night ------------------------------------------------------------------------------

local GLOW = { { GLASS, '1 0.72 0.40', 2500 }, { BEACON, '1 0.06 0.03', 3000 }, { BOARD, '1 1 1', 900 } } -- the board glows in the colours of its picture

local function glow(on)
  for _, g in ipairs(GLOW) do
    local mat = scenetree.findObject(g[1])
    if mat then
      mat:setField('emissiveFactor', 0, on and g[2] or '0 0 0')
      mat:setField('emissiveIntensityNits', 0, tostring(on and g[3] or -1))
      mat:flush()
      mat:reload()
    end
  end
end

local function dropLights()
  for _, l in ipairs(lights) do
    local obj = scenetree.findObject(l.name)
    if obj then obj:delete() end
  end
  lights = {}
end

local function newLight()
  local obj, name = createObject('SpotLight'), LIGHT .. #lights + 1
  local old = scenetree.findObject(name)
  if old then old:delete() end
  for key, value in pairs({ range = 24, innerAngle = 60, outerAngle = 135, brightness = 6, color = '1 0.72 0.42 1', castShadows = 'false', isEnabled = 'false' }) do
    obj:setField(key, 0, tostring(value))
  end
  obj.canSave = false
  obj:registerObject(name)
  scenetree.MissionGroup:addObject(obj)
  lights[#lights + 1] = { name = name }
end

function M.shine(dt)
  if #lamps == 0 or M.busy then return end
  wait = wait - dt
  if wait > 0 then return end
  wait = 0.4
  local tod = core_environment.getTimeOfDay()
  local time = tod and tonumber(tod.time)
  local night = time ~= nil and time > 0.235 and time < 0.77
  if night ~= lit then
    lit = night
    glow(night)
    if not night then dropLights() end
  end
  if not night then return end
  if #lights < min(LIGHTS, #lamps) then newLight() end
  local eye, near = core_camera.getPosition(), {}
  for _, p in ipairs(lamps) do
    local d = (p[1] - eye.x) ^ 2 + (p[2] - eye.y) ^ 2 + (p[3] - eye.z) ^ 2
    if d < LIGHTS_FAR ^ 2 then near[#near + 1] = { d, p } end
  end
  table.sort(near, function(a, b) return a[1] < b[1] end)
  local wanted, free = {}, {}
  for i = 1, min(#near, #lights) do wanted[near[i][2]] = true end
  for _, l in ipairs(lights) do
    if l.lamp and wanted[l.lamp] then wanted[l.lamp] = nil else free[#free + 1] = l end
  end
  for i = 1, min(#near, #lights) do
    local p = near[i][2]
    if wanted[p] then
      local l = table.remove(free)
      local obj = l and scenetree.findObject(l.name)
      if obj then
        local m = MatrixF(true)
        m:setFromEuler(vec3(pi / 2, 0, 0)) -- straight down
        m:setPosition(vec3(p[1], p[2], p[3]))
        obj:setTransform(m)
        if not l.lamp then obj:setField('isEnabled', 0, 'true') end
        l.lamp = p
      end
    end
  end
  for _, l in ipairs(free) do
    local obj = l.lamp and scenetree.findObject(l.name)
    if obj then obj:setField('isEnabled', 0, 'false') end
    l.lamp = nil
  end
end

function M.darken() lamps = {} end

-- from outside --------------------------------------------------------------------------------

local function clear()
  local stood = #names > 0
  for _, name in ipairs(names) do
    local obj = scenetree.findObject(name)
    if obj then obj:delete() end
  end
  names, lamps, parts, triangles, origin, meshes = {}, {}, {}, 0, nil, 0
  dropLights()
  if lit then glow(false) end
  lit, wait = false, 0
  return stood
end

-- Is this point on the bridge that was measured last?
function M.isOn(x, y, z)
  if not known then return false end
  for i = 2, #known.list do
    local a, b = known.list[i - 1], known.list[i]
    local dx, dy = b.x - a.x, b.y - a.y
    local t = max(0, min(1, ((x - a.x) * dx + (y - a.y) * dy) / max(0.01, dx * dx + dy * dy)))
    local d = sqrt((x - blend(a.x, b.x, t)) ^ 2 + (y - blend(a.y, b.y, t)) ^ 2)
    if d < a.half + 1 and abs(z - blend(a.z, b.z, t)) < 2.5 then return true end
  end
  return false
end

-- A quick look: could the thing under this point be a bridge?
function M.isBridge(x, y, z)
  terrain = core_terrain.getTerrain()
  local h = down(x, y, z + 1, 8)
  if not h then return false end
  local tx, ty = direction(x, y, h)
  local s = tx and section(x, y, h, tx, ty)
  return s ~= nil and hangs(s)
end

-- `at`: { x, y, z } on the bridge. design: a number in DESIGNS. The work is left to update().
function M.start(at, design)
  clear()
  M.info, M.problem, M.busy = nil, nil, true
  job = coroutine.create(function()
    if not scenetree.findObject(ROAD) then loadJsonMaterialsFile(FILE) end
    if not scenetree.findObject(ROAD) then error('the game did not load ' .. FILE) end
    if not known or known.at[1] ~= at[1] or known.at[2] ~= at[2] or known.at[3] ~= at[3] then
      known = nil
      for _ = 1, 10 do coroutine.yield() end -- a look that has just gone may still be in the way of the rays
      known, M.problem = measure(at)
    end
    if known then build(known, DESIGNS[design]) end
  end)
end

-- One frame of work. Returns an error, or nil
function M.update()
  if not job then return end
  sliceEnd = clock() + SLICE
  local ok, err = coroutine.resume(job)
  if ok and coroutine.status(job) ~= 'dead' then return end
  job, M.busy = nil, false
  if ok then return end
  clear()
  M.problem = 'The bridge could not be built, see the error above.'
  return tostring(err)
end

function M.stop(leaving)
  job, M.busy, M.info, M.problem = nil, false, nil, nil
  if clear() and not leaving then be:reloadCollision() end -- what was solid stays solid until then
end

function M.onLevelEnd()
  M.stop(true)
  known, terrain = nil, nil
end

return M
