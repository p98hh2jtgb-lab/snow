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
  info = nil,     -- { length, height, arches, lamps } of the bridge that stands
  problem = nil,  -- why there is none, for the panel
}

local FILE = '/art/endlessSummer/bridge/main.materials.json'
local MESH, LIGHT = 'endlessSummer_bridge_', 'endlessSummer_bridge_light_'
-- The materials. Pictures: STONE to RACE. Plain colours: IRON to ROPE. Glowing at night: GLASS to PAPER, see GLOW
local STONE, BLOCK, PLASTER, MARBLE, BRICK, WOOD, BLOOM, RACE = MESH .. 'stone', MESH .. 'block', MESH .. 'plaster', MESH .. 'marble',
  MESH .. 'brick', MESH .. 'wood', MESH .. 'bloom', MESH .. 'race'
local IRON, WHITE, RED, GOLD, TERRA, BLUE, RUBBER, BROWN, ROPE = MESH .. 'iron', MESH .. 'white', MESH .. 'red', MESH .. 'gold', MESH .. 'terra', MESH .. 'blue',
  MESH .. 'rubber', MESH .. 'brown', MESH .. 'rope'
local GLASS, BEACON, BOARD, NEON, PINK, PAPER = MESH .. 'glass', MESH .. 'beacon', MESH .. 'board', MESH .. 'neon', MESH .. 'pink', MESH .. 'paper'
local TILED = { [BLOCK] = 4, [PLASTER] = 4, [MARBLE] = 4, [BRICK] = 2, [WOOD] = 2 } -- metres of a wall in one picture

local SLICE = 0.004       -- seconds of work per frame
local STEP = 4            -- metres between two measured sections
local LONGEST = 3000      -- metres in each direction
local REACH = 16          -- metres from the middle of the deck to its edge at most
local LIFT = 0.03         -- the new surface lies this much above the old one
local CHUNK, FULL = 160, 6000 -- metres and triangles of one mesh
local POST_EVERY = 8      -- metres from one post in the wall to the next, about
local LAMP_EVERY = 4      -- a pair of lamps on every fourth post
local WALL = 0.95         -- metres, the least height of a wall. It is the same for every design
local RAISE = 0.05        -- metres of the new wall above the old one
local LIGHTS, LIGHTS_FAR = 14, 160 -- real lights at night, moved to the lamps nearest to the camera

local clock = os.clockhp or os.clock
local job, sliceEnd = nil, 0
local known = nil         -- the measured bridge { at = {x, y, z}, sections, length, ... }
local names = {}          -- the meshes that stand
local lamps, lit, wait = {}, false, 0
local WARM = '1 0.72 0.42 1'
local tint = WARM         -- the colour of the lamps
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
      e.plane = max(smooth[i], e.out) + 1.25 -- the things at both ends stand here, beside the deck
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

local SPOT = { 0.3, 0.5 } -- of the picture of the stone, without joints. A plain colour does not care.

-- Four sides between two rings of four corners { left front, right front, right back, left back }. The faces look away from the middle.
-- `ends`: 1 closes the first ring, 2 the second, 3 both. `long`: the picture runs on from ring to ring, else it stands upright
local function hull(p, low, high, ends, long)
  local mx, my, mz = 0, 0, 0
  for i = 1, 4 do
    mx, my, mz = mx + (low[i][1] + high[i][1]) / 8, my + (low[i][2] + high[i][2]) / 8, mz + (low[i][3] + high[i][3]) / 8
  end
  local tile = TILED[p.material]
  local function far(a, b) return sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2) / tile end
  for i = 1, 4 do
    local k = i % 4 + 1
    local a, b, c, d = low[i], low[k], high[k], high[i]
    local ox, oy, oz = (a[1] + b[1] + c[1] + d[1]) / 4 - mx, (a[2] + b[2] + c[2] + d[2]) / 4 - my, (a[3] + b[3] + c[3] + d[3]) / 4 - mz
    if not tile then
      quad(p, a, b, c, d, SPOT, SPOT, SPOT, SPOT, ox, oy, oz)
    elseif long or p.material == WOOD then -- the grain of the wood
      local u, v, w, l = low[1][1] + low[1][2], i * 0.25, far(a, b), far(a, d)
      quad(p, a, b, c, d, { u, v }, { u, v + w }, { u + l, v + w }, { u + l, v }, ox, oy, oz)
    else
      local w, u, v, h = far(a, b) / 2, i % 2 * 0.5, a[3] / tile, d[3] / tile
      quad(p, a, b, c, d, { u - w, v }, { u + w, v }, { u + w, h }, { u - w, h }, ox, oy, oz)
    end
  end
  for e, r in ipairs({ low, high }) do
    if ends == 3 or ends == e then
      local ox, oy, oz = (r[1][1] + r[3][1]) / 2 - mx, (r[1][2] + r[3][2]) / 2 - my, (r[1][3] + r[3][3]) / 2 - mz
      local w, d = tile and far(r[1], r[2]), tile and far(r[2], r[3])
      quad(p, r[1], r[2], r[3], r[4], tile and { 0, 0 } or SPOT, tile and { w, 0 } or SPOT, tile and { w, d } or SPOT, tile and { 0, d } or SPOT, ox, oy, oz)
    end
  end
end

-- An upright box in the frame of a section: `off` metres to the left of the middle, `along` metres on the way
local function point(f, off, along, z) return { f.x + f.nx * off + f.tx * along, f.y + f.ny * off + f.ty * along, z } end
local function ring(f, off, along, z, wide, deep)
  local w, d = wide / 2, deep / 2
  return { point(f, off - w, along - d, z), point(f, off + w, along - d, z), point(f, off + w, along + d, z), point(f, off - w, along + d, z) }
end
local function box(p, f, off, along, z0, z1, wide, deep, ends, topWide, topDeep)
  hull(p, ring(f, off, along, z0, wide, deep), ring(f, off, along, z1, topWide or wide, topDeep or deep), ends)
end

-- A beam from one point to another, `wide` across and `high` upwards
local function beam(p, a, b, wide, high, ends)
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
  hull(p, around(a), around(b), ends, true)
end

-- A round bar through points, `r` its radius or one for each point. (sx, sy) is level and across the whole bar.
local function tube(p, points, r, sides, sx, sy)
  local rings = {}
  for i, q in ipairs(points) do
    local a, b = points[i - 1] or q, points[i + 1] or q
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
      quad(p, a, b, c, d, SPOT, SPOT, SPOT, SPOT, a[4] + c[4], a[5] + c[5], a[6] + c[6])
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
  for _, p in pairs(parts) do if #p.faces > 0 then list[#list + 1] = p end end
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

-- The bridge at `s` metres from its start: place, way, and by side the wall, the ground and `plane`, see measure()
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

local PALE, KERB = { STONE, 0.36, 0.6, 2 }, { STONE, 0.4, 0.45, 2 }

-- Road, walkways and walls between two sections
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
      if za - ra.z > 0.03 or zb - rb.z > 0.03 then face(look.side or KERB, ka, ra.z, ka, za + lift, kb, rb.z, kb, zb + lift, -ox, -oy, 0) end
      face(look.side or PALE, ka, za + lift, fa, za + lift, kb, zb + lift, fb, zb + lift, 0, 0, 1)
      local ta, tb = e.z + e.tall + RAISE, g.z + g.tall + RAISE
      local oa, ob = e.out + 0.05, g.out + 0.05
      face(look.inner, fa, za, fa, ta, fb, zb, fb, tb, -ox, -oy, 0)
      -- the outer face in two parts: the wall, and the edge of the deck under it
      face(look.outer or look.inner, oa, za - 0.1, oa, ta, ob, zb - 0.1, ob, tb, ox, oy, 0)
      face(look.foot, oa, a.z - 0.9, oa, za - 0.1, ob, b.z - 0.9, ob, zb - 0.1, ox, oy, 0)
      local ca, cb, da, db = fa - 0.07, fb - 0.07, oa + 0.09, ob + 0.09
      face(look.cap, ca, ta, ca, ta + 0.14, cb, tb, cb, tb + 0.14, -ox, -oy, 0)                        -- the stone on top
      face(look.cap, ca, ta + 0.14, da, ta + 0.14, cb, tb + 0.14, db, tb + 0.14, 0, 0, 1)
      face(look.cap, da, ta, da, ta + 0.14, db, tb, db, tb + 0.14, ox, oy, 0)
      face(look.cap, oa, ta, da, ta, ob, tb, db, tb, 0, 0, -1)
      -- a closed end where the wall begins or ends
      for _, c in ipairs({ { a, a.first or a[w[1]].starts, -1, fa, oa, za, ta }, { b, b.last or b[w[1]].ends, 1, fb, ob, zb, tb } }) do
        if c[2] then
          quad(part(look.post), at(c[1], c[4] * way, c[6] - 0.3), at(c[1], c[5] * way, c[6] - 0.3), at(c[1], c[5] * way, c[7] + 0.14), at(c[1], c[4] * way, c[7] + 0.14),
            { 0.1, 0.3 }, { 0.3, 0.3 }, { 0.3, 0.7 }, { 0.1, 0.7 }, c[1].tx * c[3], c[1].ty * c[3], 0)
        end
      end
      for _, l in ipairs(look.lines or {}) do -- lines of light: two on the side of the road, one outside
        local line = { l[1], 0.5, 0.5, 1 }
        if l[2] then
          face(line, fa - 0.02, za + l[2], fa - 0.02, za + l[2] + 0.07, fb - 0.02, zb + l[2], fb - 0.02, zb + l[2] + 0.07, -ox, -oy, 0)
        else
          face(line, oa + 0.02, a.z - 0.5, oa + 0.02, a.z - 0.4, ob + 0.02, b.z - 0.5, ob + 0.02, b.z - 0.4, ox, oy, 0)
        end
      end
    end
  end
end

-- Things that stand on the walls or beside them. f = a frame, w = one of SIDES ---------------------

-- Middle and top of the new wall
local function onWall(e) return (e.edge + e.out) / 2, e.z + e.tall + RAISE + 0.14 end

-- A bunch of flowers. kind: 1 red and pink, 2 violet and yellow, 3 cherry blossoms, 4 daisies. It is flat pictures through one middle,
-- each with two sides.
local function bloom(at, r, kind, turn)
  local p, x, y, z = part(BLOOM), at[1], at[2], at[3]
  local u0, u1 = (kind - 1) / 4 + 0.001, kind / 4 - 0.001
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
  tube(part(IRON), { point(f, off, along, z), point(f, off, along, z + tall) }, { 0.035, 0.02 }, 5, f.nx, f.ny)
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

-- A round thing from its outline: { radius, height } from below, `size` times as big
local function turned(p, f, off, along, z, outline, sides, size)
  local points, r = {}, {}
  for i, o in ipairs(outline) do points[i], r[i] = point(f, off, along, z + o[2] * (size or 1)), o[1] * (size or 1) end
  tube(p, points, r, sides, f.nx, f.ny)
end

local URN = { { 0.17, 0 }, { 0.13, 0.08 }, { 0.09, 0.2 }, { 0.26, 0.34 }, { 0.34, 0.5 }, { 0.33, 0.66 }, { 0.4, 0.72 }, { 0.3, 0.74 } }
local BALL = { { 0.12, 0 }, { 0.1, 0.07 }, { 0.2, 0.13 }, { 0.26, 0.22 }, { 0.28, 0.33 }, { 0.26, 0.44 }, { 0.17, 0.55 }, { 0.02, 0.6 } }
local POT = { { 0.2, 0 }, { 0.31, 0.34 }, { 0.33, 0.46 }, { 0.39, 0.48 }, { 0.39, 0.6 }, { 0.26, 0.61 } }
local GLOBE = { { 0.12, 0 }, { 0.24, 0.07 }, { 0.31, 0.2 }, { 0.31, 0.32 }, { 0.24, 0.46 }, { 0.12, 0.53 } }
local TYRE = { { 0.2, 0 }, { 0.36, 0.02 }, { 0.41, 0.12 }, { 0.36, 0.22 }, { 0.2, 0.24 } }
local BARREL = { { 0.31, 0 }, { 0.37, 0.2 }, { 0.38, 0.35 }, { 0.36, 0.56 }, { 0.3, 0.57 } }
local ONION = { { 0.13, 0 }, { 0.16, 0.05 }, { 0.1, 0.12 }, { 0.17, 0.2 }, { 0.2, 0.3 }, { 0.14, 0.42 }, { 0.05, 0.5 }, { 0.01, 0.58 } }

-- A post in the wall. It is flat with the wall on the side of the road, a car that slides along it must not get caught.
-- Returns its middle, metres to the left of the road, and its top
local function pillar(f, w, look)
  local e = f[w[1]]
  local _, z = onWall(e)
  local wide, x = e.out - e.edge + 0.35, (e.out + e.edge + 0.15) / 2 * w[2]
  box(part(look.post), f, x, 0, e.z - 0.05, z + 0.12, wide, 0.62)
  box(part(look.top), f, x, 0, z + 0.12, z + 0.28, wide + 0.1, 0.8, 3)
  return x, z + 0.28
end

-- What stands on the posts. (x, z) = the middle and the top of the post, k = its number. Nothing is higher than the lantern
-- of the old bridge of stone, and nothing hangs over the road.
local on = {}

local function lamp(f, x, z) lamps[#lamps + 1] = point(f, x, 0, z) end

-- An old street lantern with two baskets of flowers
function on.lantern(f, w, x, z)
  local iron = part(IRON)
  tube(iron, { point(f, x, 0, z), point(f, x, 0, z + 0.12), point(f, x, 0, z + 0.3), point(f, x, 0, z + 0.7), point(f, x, 0, z + 0.78), point(f, x, 0, z + 3.3) },
    { 0.2, 0.17, 0.09, 0.075, 0.1, 0.05 }, 8, f.nx, f.ny)
  beam(iron, point(f, x, -0.75, z + 2.65), point(f, x, 0.75, z + 2.65), 0.045, 0.045, 3)
  for _, d in ipairs({ -0.68, 0.68 }) do
    local q = point(f, x, d, z + 2.1)
    beam(iron, q, point(f, x, d, z + 2.65), 0.02, 0.02)
    bloom(q, 0.42, d < 0 and 1 or 2, f.s)
  end
  box(iron, f, x, 0, z + 3.3, z + 3.36, 0.26, 0.26, 3)
  box(part(GLASS), f, x, 0, z + 3.36, z + 3.86, 0.22, 0.22, 0, 0.42, 0.42)
  box(iron, f, x, 0, z + 3.86, z + 4.12, 0.54, 0.54, 1, 0.1, 0.1)
  box(iron, f, x, 0, z + 4.12, z + 4.3, 0.05, 0.05, 2)
  lamp(f, x - 0.5 * w[2], z + 3.2)
end

function on.urn(f, w, x, z, k, look)
  turned(part(look.top), f, x, 0, z, URN, 10)
  bloom(point(f, x, 0, z + 0.92), 0.52, k % 8 == 0 and 1 or 2, f.s)
end

function on.ball(f, w, x, z, k, look) turned(part(look.top), f, x, 0, z, BALL, 10) end

-- By the sea: a white pole with a big round lamp and a ring of flowers under it
function on.globe(f, w, x, z)
  tube(part(WHITE), { point(f, x, 0, z), point(f, x, 0, z + 0.25), point(f, x, 0, z + 0.32), point(f, x, 0, z + 2.9) }, { 0.15, 0.13, 0.07, 0.05 }, 8, f.nx, f.ny)
  for _, h in ipairs({ 0.9, 2.86 }) do box(part(BLUE), f, x, 0, z + h, z + h + 0.09, 0.2, 0.2, 3) end
  beam(part(BLUE), point(f, x, -0.5, z + 2.45), point(f, x, 0.5, z + 2.45), 0.04, 0.04, 3)
  for _, d in ipairs({ -0.5, 0.5 }) do bloom(point(f, x, d, z + 2.16), 0.34, 2, f.s + d) end
  turned(part(GLASS), f, x, 0, z + 2.95, GLOBE, 10)
  turned(part(BLUE), f, x, 0, z + 3.47, { { 0.15, 0 }, { 0.1, 0.07 }, { 0.02, 0.2 } }, 8)
  lamp(f, x - 0.4 * w[2], z + 2.9)
end

function on.pot(f, w, x, z, k)
  turned(part(TERRA), f, x, 0, z, POT, 10)
  bloom(point(f, x, 0, z + 0.9), 0.56, k % 8 == 0 and 1 or 2, f.s)
end

function on.smallPot(f, w, x, z, k)
  turned(part(k % 4 == 1 and BLUE or TERRA), f, x, 0, z, POT, 8, 0.62)
  bloom(point(f, x, 0, z + 0.55), 0.34, k % 4 == 1 and 4 or 1, f.s)
end

-- The race track: two strong lamps on a short mast
function on.track(f, w, x, z)
  local iron, way = part(IRON), w[2]
  box(part(RED), f, x, 0, z, z + 0.3, 0.3, 0.3, 2)
  tube(iron, { point(f, x, 0, z + 0.25), point(f, x, 0, z + 3.3), point(f, x - 0.2 * way, 0, z + 3.6) }, { 0.07, 0.06, 0.05 }, 6, f.tx, f.ty)
  beam(iron, point(f, x - 0.2 * way, -0.75, z + 3.6), point(f, x - 0.2 * way, 0.75, z + 3.6), 0.08, 0.08, 3)
  for _, d in ipairs({ -0.5, 0.5 }) do -- each looks down on the road
    local a, b = point(f, x - 0.14 * way, d, z + 3.72), point(f, x - 0.34 * way, d, z + 3.5)
    beam(iron, a, b, 0.62, 0.42, 3)
    beam(part(GLASS), b, point(f, x - 0.37 * way, d, z + 3.467), 0.52, 0.34, 3)
  end
  lamp(f, x - 0.5 * way, z + 3.3)
end

function on.flag(f, w, x, z, k) flag(f, x, 0, z - 0.05, 2.5, (floor(k / 2) + (w[2] == 1 and 0 or 2)) % 4 + 1, 1.3, 0.85) end

-- Old tyres, one on the other, and a red light on top
function on.tyres(f, w, x, z)
  x = x + 0.12 * w[2]
  for i = 0, 2 do turned(part(i == 1 and WHITE or i == 0 and RUBBER or RED), f, x, 0, z + i * 0.24, TYRE, 10) end
  box(part(IRON), f, x, 0, z, z + 0.76, 0.3, 0.3, 2)
  turned(part(BEACON), f, x, 0, z + 0.76, { { 0.11, 0 }, { 0.11, 0.12 }, { 0.07, 0.19 }, { 0.01, 0.21 } }, 8)
end

-- The king's bridge: a golden branch with three round lamps
function on.branch(f, w, x, z)
  local gold = part(GOLD)
  turned(gold, f, x, 0, z, { { 0.24, 0 }, { 0.24, 0.08 }, { 0.1, 0.2 }, { 0.07, 0.55 }, { 0.14, 0.68 }, { 0.07, 0.8 }, { 0.05, 2.1 }, { 0.12, 2.2 }, { 0.05, 2.32 }, { 0.05, 2.75 }, { 0.12, 2.82 } }, 8)
  for _, d in ipairs({ -1, 1 }) do
    local points = {}
    for i = 0, 4 do
      local a = pi * i / 4
      points[i + 1] = point(f, x, d * (0.3 - 0.3 * cos(a)), z + 2.12 - 0.22 * sin(a) + 0.03 * i)
    end
    tube(gold, points, 0.035, 5, f.nx, f.ny)
    turned(part(GLASS), f, x, d * 0.6, z + 2.24, GLOBE, 8, 0.78)
  end
  turned(part(GLASS), f, x, 0, z + 2.84, GLOBE, 10)
  turned(gold, f, x, 0, z + 3.36, { { 0.13, 0 }, { 0.05, 0.06 }, { 0.01, 0.26 } }, 6)
  lamp(f, x - 0.4 * w[2], z + 2.7)
end

function on.goldUrn(f, w, x, z)
  turned(part(GOLD), f, x, 0, z, URN, 10)
  bloom(point(f, x, 0, z + 0.92), 0.52, 1, f.s)
end

-- A needle of marble with a golden tip
function on.needle(f, w, x, z)
  box(part(MARBLE), f, x, 0, z, z + 0.18, 0.5, 0.5, 2)
  box(part(MARBLE), f, x, 0, z + 0.18, z + 1.35, 0.34, 0.34, 0, 0.2, 0.2)
  box(part(GOLD), f, x, 0, z + 1.35, z + 1.62, 0.22, 0.22, 1, 0.01, 0.01)
end

function on.goldBall(f, w, x, z) turned(part(GOLD), f, x, 0, z, BALL, 10, 0.85) end

-- Red bricks: an iron pole with two hanging lanterns
function on.twins(f, w, x, z)
  local iron, glass = part(IRON), part(GLASS)
  turned(iron, f, x, 0, z, { { 0.2, 0 }, { 0.17, 0.14 }, { 0.08, 0.3 }, { 0.055, 3.1 }, { 0.09, 3.16 }, { 0.09, 3.24 }, { 0.01, 3.5 } }, 8)
  for _, d in ipairs({ -1, 1 }) do
    tube(iron, { point(f, x, d * 0.04, z + 2.5), point(f, x, d * 0.3, z + 2.95), point(f, x, d * 0.6, z + 3.1), point(f, x, d * 0.8, z + 2.98) }, 0.03, 5, f.nx, f.ny)
    box(iron, f, x, d * 0.8, z + 2.72, z + 2.98, 0.42, 0.42, 1, 0.08, 0.08)
    box(glass, f, x, d * 0.8, z + 2.3, z + 2.72, 0.2, 0.2, 0, 0.34, 0.34)
    box(iron, f, x, d * 0.8, z + 2.23, z + 2.3, 0.24, 0.24, 3)
  end
  lamp(f, x - 0.5 * w[2], z + 2.2)
end

-- A trough full of flowers. mat: what it is made of
local function trough(f, x, along, z, mat, first, second, turn)
  box(part(mat), f, x, along, z, z + 0.34, 0.36, 1.5, 3, 0.46, 1.6)
  for k = -1, 1 do bloom(point(f, x, along + k * 0.5, z + 0.52), 0.38, k == 0 and second or first, turn + k) end
end
function on.trough(f, w, x, z, k) trough(f, x, 0, z, STONE, k % 8 == 0 and 1 or 4, 1, f.s) end
function on.cone(f, w, x, z) box(part(STONE), f, x, 0, z, z + 0.45, 0.6, 0.6, 0, 0.02, 0.02) end

-- Wood: a pole with an arm, an old lantern hangs from it
function on.woodLamp(f, w, x, z)
  local wood, iron = part(WOOD), part(IRON)
  box(wood, f, x, 0, z, z + 3.3, 0.24, 0.24, 2)
  beam(wood, point(f, x, -0.25, z + 3.05), point(f, x, 1, z + 3.05), 0.16, 0.18, 3)
  beam(wood, point(f, x, 0.1, z + 2.35), point(f, x, 0.72, z + 2.98), 0.1, 0.12)
  beam(iron, point(f, x, 0.8, z + 2.97), point(f, x, 0.8, z + 2.72), 0.02, 0.02)
  box(iron, f, x, 0.8, z + 2.6, z + 2.74, 0.4, 0.4, 3, 0.1, 0.1)
  box(part(GLASS), f, x, 0.8, z + 2.22, z + 2.6, 0.26, 0.26)
  box(iron, f, x, 0.8, z + 2.15, z + 2.22, 0.34, 0.34, 3)
  lamp(f, x - 0.5 * w[2], z + 2.2)
end

function on.barrel(f, w, x, z, k)
  turned(part(BROWN), f, x, 0, z, BARREL, 10)
  for _, h in ipairs({ 0.1, 0.42 }) do turned(part(IRON), f, x, 0, z + h, { { 0.37, 0 }, { 0.385, 0.02 }, { 0.385, 0.06 }, { 0.37, 0.08 } }, 10) end
  bloom(point(f, x, 0, z + 0.86), 0.56, k % 8 == 0 and 4 or 1, f.s)
end
function on.roof(f, w, x, z) box(part(WOOD), f, x, 0, z, z + 0.32, 0.62, 0.62, 0, 0.04, 0.04) end

-- The bridge of light: a white blade that leans over the wall, a line of light runs up its edge
function on.blade(f, w, x, z)
  local way = w[2]
  local a, b = point(f, x + 0.1 * way, 0, z), point(f, x - 0.35 * way, 0, z + 3.7)
  beam(part(WHITE), a, b, 0.42, 0.14, 3)
  beam(part(NEON), point(f, x + 0.02 * way, 0, z + 0.1), point(f, x - 0.42 * way, 0, z + 3.66), 0.12, 0.05, 3)
  box(part(GLASS), f, x - 0.42 * way, 0, z + 3.66, z + 3.76, 0.34, 1.3, 1)
  box(part(WHITE), f, x - 0.42 * way, 0, z + 3.76, z + 3.84, 0.4, 1.4, 3)
  lamp(f, x - 0.5 * way, z + 3.6)
end
function on.cube(f, w, x, z, k)
  box(part(WHITE), f, x, 0, z + 0.08, z + 0.6, 0.62, 0.62, 3)
  box(part(k % 8 == 0 and NEON or PINK), f, x, 0, z, z + 0.08, 0.5, 0.5)
  bloom(point(f, x, 0, z + 0.84), 0.5, 2, f.s)
end
function on.moon(f, w, x, z)
  turned(part(WHITE), f, x, 0, z, { { 0.26, 0 }, { 0.16, 0.12 }, { 0.14, 0.24 } }, 10)
  turned(part(GLASS), f, x, 0, z + 0.2, GLOBE, 12, 1.25)
end
function on.stub(f, w, x, z, k)
  box(part(k % 4 == 1 and NEON or PINK), f, x, 0, z, z + 0.1, 0.34, 0.34)
  box(part(WHITE), f, x, 0, z + 0.1, z + 0.24, 0.42, 0.42, 3)
end

-- The Japanese garden: two paper lanterns on a red pole
function on.paper(f, w, x, z)
  local red, iron = part(RED), part(IRON)
  tube(iron, { point(f, x, 0, z), point(f, x, 0, z + 0.3) }, 0.14, 8, f.nx, f.ny)
  tube(red, { point(f, x, 0, z + 0.3), point(f, x, 0, z + 3.1) }, 0.1, 8, f.nx, f.ny)
  turned(part(GOLD), f, x, 0, z + 3.1, ONION, 8, 0.8)
  for _, d in ipairs({ -1, 1 }) do
    beam(red, point(f, x, 0, z + 2.8), point(f, x, d * 0.75, z + 2.8), 0.12, 0.12, 3)
    beam(red, point(f, x, d * 0.75, z + 2.8), point(f, x, d * 1.02, z + 2.93), 0.12, 0.12, 3)
    box(iron, f, x, d * 0.68, z + 2.6, z + 2.68, 0.2, 0.2, 3)
    turned(part(PAPER), f, x, d * 0.68, z + 2.02, { { 0.13, 0 }, { 0.24, 0.1 }, { 0.29, 0.29 }, { 0.24, 0.48 }, { 0.13, 0.58 } }, 10)
    box(iron, f, x, d * 0.68, z + 1.95, z + 2.02, 0.2, 0.2, 3)
  end
  lamp(f, x - 0.5 * w[2], z + 2.1)
end

-- A small cherry tree in bloom
function on.cherry(f, w, x, z)
  box(part(BLUE), f, x, 0, z, z + 0.26, 0.56, 0.7, 3, 0.66, 0.84)
  local bark = part(BROWN)
  tube(bark, { point(f, x, 0, z + 0.2), point(f, x, 0.12, z + 0.62), point(f, x, -0.02, z + 1), point(f, x, 0.1, z + 1.35) }, { 0.09, 0.07, 0.055, 0.03 }, 6, f.nx, f.ny)
  tube(bark, { point(f, x, 0.1, z + 0.6), point(f, x, 0.42, z + 0.95) }, { 0.05, 0.025 }, 5, f.nx, f.ny)
  tube(bark, { point(f, x, 0, z + 0.95), point(f, x, -0.4, z + 1.2) }, { 0.045, 0.02 }, 5, f.nx, f.ny)
  for _, q in ipairs({ { 0.1, 1.62, 0.52 }, { 0.5, 1.14, 0.42 }, { -0.46, 1.32, 0.44 } }) do bloom(point(f, x, q[1], z + q[2]), q[3], 3, f.s + q[1]) end
end

-- A lantern of stone with a fire in it
function on.fire(f, w, x, z)
  local stone = part(STONE)
  box(stone, f, x, 0, z, z + 0.14, 0.56, 0.56, 2, 0.44, 0.44)
  box(stone, f, x, 0, z + 0.14, z + 0.6, 0.2, 0.2)
  box(stone, f, x, 0, z + 0.6, z + 0.72, 0.3, 0.3, 3, 0.52, 0.52)
  box(part(PAPER), f, x, 0, z + 0.72, z + 1.02, 0.34, 0.34)
  for _, a in ipairs({ -1, 1 }) do for _, c in ipairs({ -1, 1 }) do box(stone, f, x + a * 0.18, c * 0.18, z + 0.72, z + 1.02, 0.08, 0.08) end end
  box(stone, f, x, 0, z + 1.02, z + 1.3, 0.7, 0.7, 1, 0.2, 0.2)
  turned(stone, f, x, 0, z + 1.28, ONION, 6, 0.45)
end
function on.onion(f, w, x, z) turned(part(GOLD), f, x, 0, z, ONION, 10) end

-- What stands beside the road at both ends, outside the walls. f = a frame there ---------------------
local gates = {}

-- Its middle to the left of the road, the height of the road, and where the ground is. It is not carried on for ever.
local function beside(f, w)
  local e = f[w[1]]
  return e.plane * w[2], f.flat, max(e.ground - 1, f.flat - 6)
end

function gates.pylon(f, w, look)
  local mat, cap, rise = part(look.stone), part(look.top), 2.4
  local x, z, foot = beside(f, w)
  box(mat, f, x, 0, foot, z + rise + 0.5, 1.5, 1.7)
  box(cap, f, x, 0, z + rise + 0.5, z + rise + 0.75, 1.9, 2.1, 3)
  box(mat, f, x, 0, z + rise + 0.75, z + rise + 1.35, 1.1, 1.3, 2, 0.8, 0.8)
  box(part(GLASS), f, x, 0, z + rise + 1.35, z + rise + 1.7, 0.35, 0.35, 3, 0.6, 0.6)
  box(part(GLASS), f, x, 0, z + rise + 1.7, z + rise + 2.05, 0.6, 0.6, 2, 0.3, 0.3)
  lamp(f, x - 1.4 * w[2], z + rise + 1.7)
end

-- A small lighthouse, white and blue
function gates.lighthouse(f, w)
  local x, z, foot = beside(f, w)
  box(part(PLASTER), f, x, 0, foot, z + 0.25, 1.9, 1.9, 2)
  local function radius(h) return 0.72 - 0.075 * h end
  for i = 0, 4 do
    local a, b = i * 0.56, (i + 1) * 0.56
    tube(part(i % 2 == 0 and WHITE or BLUE), { point(f, x, 0, z + 0.25 + a), point(f, x, 0, z + 0.25 + b) }, { radius(a), radius(b) }, 14, f.nx, f.ny)
  end
  turned(part(WHITE), f, x, 0, z + 3.05, { { 0.3, 0 }, { 0.72, 0.04 }, { 0.72, 0.14 }, { 0.3, 0.16 } }, 14)
  turned(part(GLASS), f, x, 0, z + 3.2, { { 0.34, 0 }, { 0.36, 0.35 }, { 0.34, 0.62 } }, 12)
  turned(part(BLUE), f, x, 0, z + 3.8, { { 0.3, 0 }, { 0.5, 0.02 }, { 0.42, 0.2 }, { 0.22, 0.38 }, { 0.04, 0.46 }, { 0.02, 0.7 } }, 14)
  lamp(f, x - 1.2 * w[2], z + 3.4)
end

-- A tower of big tyres with a flag
function gates.tyres(f, w)
  local x, z, foot = beside(f, w)
  box(part(STONE), f, x, 0, foot, z + 0.1, 2, 2, 2)
  for i = 0, 4 do turned(part(i % 2 == 0 and RED or WHITE), f, x, 0, z + 0.1 + i * 0.46, TYRE, 14, 1.92) end
  tube(part(IRON), { point(f, x, 0, z), point(f, x, 0, z + 2.38) }, 0.42, 8, f.nx, f.ny)
  turned(part(BEACON), f, x, 0, z + 2.4, { { 0.2, 0 }, { 0.2, 0.18 }, { 0.12, 0.3 }, { 0.01, 0.34 } }, 10)
  flag(f, x + 0.5 * w[2], 0, z + 1.6, 2.9, 2, 1.9, 1.2)
  lamp(f, x - 1.2 * w[2], z + 2.6)
end

-- A tower of a castle with lit windows
function gates.castle(f, w)
  local brick, stone, glass = part(BRICK), part(STONE), part(GLASS)
  local x, z, foot = beside(f, w)
  box(brick, f, x, 0, foot, z + 3.1, 1.7, 1.8)
  box(stone, f, x, 0, z + 0.9, z + 1.05, 1.82, 1.92, 3)
  box(stone, f, x, 0, z + 3.1, z + 3.3, 1.95, 2.05, 3)
  box(brick, f, x, 0, z + 3.3, z + 3.6, 1.95, 2.05, 2)
  for _, a in ipairs({ -1, 1 }) do
    for _, c in ipairs({ -1, 0, 1 }) do
      box(brick, f, x + a * 0.8, c * 0.82, z + 3.6, z + 4, 0.36, 0.42)
      box(stone, f, x + a * 0.8, c * 0.82, z + 4, z + 4.08, 0.42, 0.48, 2)
    end
    box(stone, f, x + a * 0.84, 0, z + 1.55, z + 2.6, 0.08, 0.62, 3)
    box(glass, f, x + a * 0.88, 0, z + 1.65, z + 2.5, 0.06, 0.42)
    box(stone, f, x, a * 0.89, z + 1.55, z + 2.6, 0.62, 0.08, 3)
    box(glass, f, x, a * 0.93, z + 1.65, z + 2.5, 0.42, 0.06)
  end
  lamp(f, x - 1.3 * w[2], z + 2.4)
end

-- A thick post with a roof, and an old wheel of a cart leans on it
function gates.wheel(f, w)
  local wood, iron, brown = part(WOOD), part(IRON), part(BROWN)
  local x, z, foot = beside(f, w)
  box(wood, f, x, 0, foot, z + 3.2, 0.7, 0.7)
  beam(wood, point(f, x, -0.8, z + 2.9), point(f, x, 0.8, z + 2.9), 0.3, 0.3, 3)
  box(brown, f, x, 0, z + 3.2, z + 3.9, 1.5, 1.5, 1, 0.1, 0.1)
  for _, d in ipairs({ -0.6, 0.6 }) do
    beam(iron, point(f, x, d, z + 2.75), point(f, x, d, z + 2.55), 0.02, 0.02)
    box(iron, f, x, d, z + 2.45, z + 2.56, 0.36, 0.36, 3, 0.1, 0.1)
    box(part(GLASS), f, x, d, z + 2.1, z + 2.45, 0.24, 0.24)
    box(iron, f, x, d, z + 2.04, z + 2.1, 0.3, 0.3, 3)
  end
  -- it stands on the edge of the deck
  local out, r, hub = f[w[1]].plane + 0.46, 0.72, nil
  hub = point(f, out * w[2], 0, z + 0.74)
  box(wood, f, x, 0, foot, z, 1.6, 1.8, 2)
  local function rim(a) return point(f, out * w[2], r * cos(a), z + 0.74 + r * sin(a)) end
  for i = 1, 12 do beam(brown, rim((i - 1) * pi / 6 - 0.03), rim(i * pi / 6 + 0.03), 0.1, 0.1) end
  for i = 0, 3 do beam(brown, rim(i * pi / 4), rim(i * pi / 4 + pi), 0.05, 0.05) end
  beam(iron, point(f, (out - 0.1) * w[2], 0, hub[3]), point(f, (out + 0.12) * w[2], 0, hub[3]), 0.22, 0.22, 3)
  lamp(f, x - 1.2 * w[2], z + 2.2)
end

-- A white needle with edges of light
function gates.crystal(f, w)
  local x, z, foot = beside(f, w)
  box(part(WHITE), f, x, 0, foot, z + 0.2, 1.7, 1.7, 2)
  box(part(WHITE), f, x, 0, z + 0.2, z + 4.1, 1.05, 1.05, 0, 0.3, 0.3)
  box(part(NEON), f, x, 0, z + 4.1, z + 4.5, 0.3, 0.3, 0, 0.02, 0.02)
  for i, c in ipairs({ { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } }) do
    beam(part(i % 2 == 0 and NEON or PINK), point(f, x + c[1] * 0.53, c[2] * 0.53, z + 0.2), point(f, x + c[1] * 0.155, c[2] * 0.155, z + 4.1), 0.09, 0.09)
  end
  lamp(f, x - 1.2 * w[2], z + 3.4)
end

-- A red gate of a temple. It stands beside the road, a car does not go through it.
function gates.temple(f, w)
  local red, iron = part(RED), part(IRON)
  local x, z, foot = beside(f, w)
  box(part(STONE), f, x, 0, foot, z + 0.08, 1.6, 3.6, 2)
  for _, d in ipairs({ -1, 1 }) do
    tube(iron, { point(f, x, d * 1.12, z), point(f, x, d * 1.12, z + 0.45) }, 0.22, 10, f.nx, f.ny)
    tube(red, { point(f, x, d * 1.12, z + 0.45), point(f, x, d * 1, z + 3.5) }, { 0.17, 0.15 }, 10, f.nx, f.ny)
    beam(iron, point(f, x, 0, z + 3.78), point(f, x, d * 1.2, z + 3.82), 0.52, 0.14, 3)
    beam(iron, point(f, x, d * 1.2, z + 3.82), point(f, x, d * 1.85, z + 4), 0.52, 0.14, 3)
    beam(red, point(f, x, 0, z + 3.6), point(f, x, d * 1.65, z + 3.66), 0.32, 0.24, 3)
  end
  beam(red, point(f, x, -1.5, z + 2.85), point(f, x, 1.5, z + 2.85), 0.16, 0.26, 3)
  box(part(GOLD), f, x, 0, z + 2.98, z + 3.5, 0.2, 0.4, 3)
  turned(part(PAPER), f, x, 0, z + 1.95, { { 0.16, 0 }, { 0.33, 0.14 }, { 0.39, 0.38 }, { 0.33, 0.62 }, { 0.16, 0.76 } }, 12)
  box(iron, f, x, 0, z + 2.71, z + 2.8, 0.26, 0.26, 3)
  lamp(f, x - 1.2 * w[2], z + 2.6)
end

-- From one post to the next --------------------------------------------------------------------------
-- f and g are the frames at both, k counts them from 0, h is half way
local between = {}

-- A place at the side: `off` metres from the middle of the road, z above it
local function at(q, w, off, z) return point(q, off * w[2], 0, q.flat + z) end

-- A beam along the edge of the deck, its top at z
local function edge(f, g, w, mat, wide, high, z, out)
  beam(part(mat), at(f, w, f[w[1]].out + out, z - high / 2), at(g, w, g[w[1]].out + out, z - high / 2), wide, high)
end

function between.sea(f, g, w, k, h)
  if k % 2 == 1 and h[w[1]].tall > 0 then -- flowers hang down outside
    local _, z = onWall(h[w[1]])
    for i = -2, 2 do bloom(point(h, (h[w[1]].out + 0.2) * w[2], i * 0.8, z - 0.1 - 0.12 * (i % 2)), 0.5, k % 4 == 1 and 2 or 1, i) end
  end
end

function between.race(f, g, w, k, h, b)
  edge(f, g, w, STONE, 0.7, 0.9, -0.85, -0.3)
  local e, way = h[w[1]], w[2]
  if e.tall > 0.6 then -- a board of lights in the wall, its arrows point the way of the traffic
    local n = h[w[1]].tall > 1.4 and 0.45 or 0.31
    local a, c = frameAt(b.list, h.s - 4 * n), frameAt(b.list, h.s + 4 * n)
    local p, q = a[w[1]], c[w[1]]
    local za, zc = p.z + p.tall / 2 + 0.08, q.z + q.tall / 2 + 0.08
    local function spot(fr, side, z) return point(fr, (side.edge - 0.065) * way, 0, z) end
    quad(part(BOARD), spot(a, p, za - n), spot(c, q, zc - n), spot(c, q, zc + n), spot(a, p, za + n), { way, 0.25 }, { 0, 0.25 }, { 0, 0.375 }, { way, 0.375 },
      -h.nx * way, -h.ny * way, 0)
  end
end

function between.brick(f, g, w, k, h)
  if k % 2 == 0 and h[w[1]].tall > 0 then
    local _, z = onWall(h[w[1]])
    trough(h, (h[w[1]].out + 0.32) * w[2], 0, z - 0.42, IRON, 1, 4, k)
  end
end

function between.timber(f, g, w, k, h)
  edge(f, g, w, WOOD, 0.3, 0.6, -0.8, 0.02)
  local e, q = f[w[1]], g[w[1]]
  if e.tall > 0 and q.tall > 0 then -- two ropes from post to post
    for i, high in ipairs({ 0.42, 0.24 }) do
      local points = {}
      for j = 0, 6 do
        local t = j / 6
        local fr = j == 0 and f or j == 6 and g or frameAt(h.list, blend(f.s, g.s, t))
        local x, z = onWall(fr[w[1]])
        points[j + 1] = point(fr, x * w[2], 0, z + high - 0.16 * i * 4 * t * (1 - t) * 0.6)
      end
      tube(part(ROPE), points, 0.028, 5, f.nx, f.ny)
    end
  end
end

function between.night(f, g, w)
  edge(f, g, w, WHITE, 0.5, 0.7, -0.85, -0.2)
end

function between.garden(f, g, w)
  edge(f, g, w, RED, 0.34, 0.4, -0.84, 0.05)
  edge(f, g, w, IRON, 0.5, 0.1, -0.76, 0.05)
end

-- Frames near the places `spots`, metres from the start, but not with a leg on a road that runs under the bridge.
-- f.free: nothing is in the way there
local function place(b, spots, tries)
  local out = {}
  for i, s in ipairs(spots) do
    local t = { s = s, spots = {} }
    for k, d in ipairs(tries) do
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

-- What the bridge stands on --------------------------------------------------------------------------

local PIER, ARCH = 2.4, 12 -- metres along the bridge, and pieces of one arch

-- Arches of stone from pier to pier. They hide what the old bridge stands on. Returns how many there are.
-- arch: wall, trim = what they are made of; wide = { at least, at most, share of the height }; flat = 1 for a half circle, less for a flat arch
local function arcade(b, arch)
  local tile, trim = TILED[arch.wall], arch.trim
  local n = max(1, floor(b.length / max(arch.wide[1], min(arch.wide[2], b.height * arch.wide[3])) + 0.5))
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
    local rise = open and min((s1 - s0) / 2 * arch.flat, max(depth * 0.35, depth - crown - 5)) or 0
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
          quad(part(arch.wall), at(f, e, 0, min(za, ta)), at(g, h, 0, min(zc, tc)), at(g, h, 0, tc), at(f, e, 0, ta),
            { f.s / tile, min(za, ta) / tile }, { g.s / tile, min(zc, tc) / tile }, { g.s / tile, tc / tile }, { f.s / tile, ta / tile }, ox, oy, 0)
        end
        if open then -- a ring of pale stones round the opening
          local r0, r1 = min(ta, a.z + 0.55), min(tc, c.z + 0.55)
          quad(part(trim), at(f, e, 0.1, a.z - 0.03), at(g, h, 0.1, c.z - 0.03), at(g, h, 0.1, r1), at(f, e, 0.1, r0), SPOT, SPOT, SPOT, SPOT, ox, oy, 0)
          quad(part(trim), at(f, e, 0.1, r0), at(g, h, 0.1, r1), at(g, h, 0, r1), at(f, e, 0, r0), SPOT, SPOT, SPOT, SPOT, 0, 0, 1)
        end
        beam(part(trim), at(f, e, 0.05, ta - 0.05), at(g, h, 0.05, tc - 0.05), 0.42, 0.34)
      end
      if open then
        local function at(fr, side, way, z) return point(fr, (side.out + out + 0.1) * way, 0, z) end
        local wide = (f.left.out + f.right.out) / tile
        quad(part(arch.wall), at(f, f.left, 1, a.z), at(f, f.right, -1, a.z), at(g, g.right, -1, c.z), at(g, g.left, 1, c.z),
          { 0, f.s / tile }, { wide, f.s / tile }, { wide, g.s / tile }, { 0, g.s / tile }, 0, 0, -1)
      end
    end
    if open then
      count = count + 1
      for _, w in ipairs(SIDES) do -- the stone in the middle of the ring
        local x = (mid[w[1]].out + out + 0.1) * w[2]
        box(part(arch.key), mid, x, 0, mid.flat - crown - 0.12, mid.flat - crown + 0.75, 0.3, 0.55, 3, 0.34, 0.8)
      end
    end
    q.z = min(q.z or huge, open and q.f.flat - crown - rise or q.f.flat - 0.5)
    p.z = min(p.z or huge, open and p.f.flat - crown - rise or p.f.flat - 0.5)
    if p.pier then
      local f = p.f
      local l, r = f.left.out + out + 0.3, f.right.out + out + 0.3
      local off, wide = (l - r) / 2, l + r
      local ground = min(f.left.ground, f.right.ground) - 2
      box(part(arch.wall), f, off, 0, p.z, f.flat - 0.6, wide - 0.2, PIER + 0.1)
      box(part(trim), f, off, 0, p.z - 0.35, p.z + 0.05, wide + 0.5, PIER + 0.8, 3)
      if f.free and ground < p.z - 0.4 then
        local more = 1 + 0.018 * (p.z - ground)
        box(part(arch.wall), f, off, 0, ground, p.z - 0.3, wide * more, PIER * more, 0, wide, PIER)
      else -- a road runs here: the arches end in the air, on a bracket
        box(part(trim), f, off, 0, p.z - 1.3, p.z - 0.35, wide - 1, PIER * 0.3, 1, wide, PIER)
      end
    end
    emit()
  end
  emit(true)
  return count
end

-- Legs under the bridge about every `every` metres. leg(f, l, r, z, low): from l to r metres to the left of the middle, down from z to `low`
local function legs(b, every, leg)
  local last
  for _, f in ipairs(place(b, shares(b, max(1, floor(b.length / every + 0.5))), { 0, 3, -3, 6, -6, 9, -9 })) do
    local chunk = floor(f.s / CHUNK)
    if chunk ~= last then
      emit(true)
      origin, last = { f.x, f.y, f.z }, chunk
    end
    local low = min(f.left.ground, f.right.ground) - 2
    if f.free and f.flat - low > 4.5 then leg(f, f.left.out, -f.right.out, f.flat - 0.9, low) end
    emit()
  end
  emit(true)
  return 0
end

-- The race track: round columns with a red and white collar
local function columns(b)
  return legs(b, 30, function(f, l, r, z, low)
    local stone = part(STONE)
    beam(stone, point(f, l, 0, z - 0.75), point(f, r, 0, z - 0.75), 1.8, 1.3, 3)
    for _, t in ipairs({ 0.2, 0.8 }) do
      local x = blend(l, r, t)
      tube(stone, { point(f, x, 0, low), point(f, x, 0, z - 1.3) }, { 0.95, 0.78 }, 14, f.nx, f.ny)
      for i = 0, 3 do
        tube(part(i % 2 == 0 and RED or WHITE), { point(f, x, 0, z - 1.55 - i * 0.5), point(f, x, 0, z - 2.05 - i * 0.5) }, 0.9, 14, f.nx, f.ny)
      end
    end
  end)
end

-- Wood: slanting legs with crosses between them
local function trestle(b)
  return legs(b, 11, function(f, l, r, z, low)
    local wood, high = part(WOOD), z - low
    local mid, half = (l + r) / 2, (l - r) / 2 - 0.3
    local function x(t, down) return mid + half * t + t * down * (abs(t) == 1 and 0.12 or 0.1) end
    local function spot(t, down, along) return point(f, x(t, down), along or 0, z - down) end
    beam(wood, spot(1.08, 0.3), spot(-1.08, 0.3), 0.5, 0.6, 3)
    for _, t in ipairs({ -1, -0.36, 0.36, 1 }) do beam(wood, spot(t, 0.5), spot(t, high), 0.46, 0.46) end
    for _, t in ipairs({ -1, 1 }) do -- and to the deck before and behind
      for _, way in ipairs({ -1, 1 }) do beam(wood, spot(t, min(4.4, high - 0.5)), point(f, x(t, 0), way * 3.4, z - 0.1), 0.26, 0.26) end
    end
    local n = max(1, min(8, floor(high / 7 + 0.4)))
    for i = 1, n do
      local a, c = high * (i - 1) / n + 0.6, high * i / n
      for _, way in ipairs({ -1, 1 }) do beam(wood, spot(way, a, way * 0.3), spot(-way, c, way * 0.3), 0.16, 0.34) end
      if i < n then for _, way in ipairs({ -1, 1 }) do beam(wood, spot(1.06, c, way * 0.32), spot(-1.06, c, way * 0.32), 0.18, 0.4, 3) end end
    end
  end)
end

-- The bridge of light: white legs that open like a glass, with lines of light
local function glasses(b)
  return legs(b, 34, function(f, l, r, z, low)
    local white, neon = part(WHITE), part(NEON)
    local x, open = (l + r) / 2, max(low + 1, z - 5)
    box(white, f, x, 0, low, open, 2.4, 1.6)
    box(white, f, x, 0, open, z, 2.4, 1.6, 2, l - r - 0.4, 1.8)
    for _, way in ipairs({ -1, 1 }) do
      box(neon, f, x + 1.2 * way, 0, low, open, 0.08, 0.22)
      beam(neon, point(f, x + 1.2 * way, 0, open), point(f, way == 1 and l - 0.2 or r + 0.2, 0, z), 0.22, 0.08)
      for _, d in ipairs({ -1, 1 }) do box(part(PINK), f, x, d * 0.8, low, open, 0.22, 0.08) end
    end
  end)
end

-- The garden: red posts with beams through them
local function stilts(b)
  return legs(b, 10, function(f, l, r, z, low)
    local red, iron, high = part(RED), part(IRON), z - low
    local thick = min(0.55, 0.32 + high * 0.006)
    for _, x in ipairs({ l - 0.25, r + 0.25 }) do
      tube(red, { point(f, x, 0, low), point(f, x, 0, z + 0.1) }, thick, 10, f.nx, f.ny)
      tube(iron, { point(f, x, 0, low), point(f, x, 0, low + 3.2) }, thick + 0.05, 10, f.nx, f.ny)
    end
    local n = max(1, min(8, floor(high / 8 + 0.6)))
    for i = 0, n - 1 do
      local d = z - 1.3 - (high - 3.5) * i / n
      beam(red, point(f, l + 0.5, 0, d), point(f, r - 0.5, 0, d), 0.3, 0.44, 3)
      for _, x in ipairs({ l + 0.54, r - 0.54 }) do beam(iron, point(f, x - 0.05, 0, d), point(f, x + 0.05, 0, d), 0.34, 0.48, 3) end
    end
  end)
end

-- The designs. All have the same wall: as high as the old one, or WALL. ---------------------------------
-- road: its material. inner, outer, cap, foot: the skins of the walls, see `face` in deck(). lines: lines of light on them.
-- side: of the walkways, else pale stone. post, top: of the posts in the wall. lamp, big, second, small: what stands on them in turn, see `on`. gate: at both ends.
-- between: from post to post. under: what carries it, gives the number of arches. light: the colour of the lamps, else warm

local function plain(mat) return { mat, 0.5, 0.5, 1e9 } end
local function wall(name) return { MESH .. name, 0, 1, 2 } end

local DESIGNS = {
  { -- by the sea
    road = 'sea_road', inner = wall('sea'), foot = { PLASTER, 0.02, 0.22, 4 }, cap = plain(TERRA), post = WHITE, top = TERRA,
    lamp = on.globe, big = on.pot, small = on.smallPot, gate = gates.lighthouse, between = between.sea,
    arch = { wall = PLASTER, trim = TERRA, key = BLUE, wide = { 10, 17, 0.55 }, flat = 1 } },
  { -- the race track
    road = 'race_road', inner = { RACE, 0.001, 0.124, 4.4 }, foot = { RACE, 0.127, 0.248, 3.2 }, cap = plain(RED), post = WHITE, top = RED,
    lamp = on.track, big = on.tyres, small = on.flag, gate = gates.tyres, between = between.race, under = columns, start = true, light = '0.92 0.96 1 1' },
  { -- the king's bridge
    road = 'royal_road', inner = wall('royal'), foot = { MARBLE, 0.02, 0.22, 4 }, cap = plain(WHITE), post = WHITE, top = WHITE, stone = MARBLE,
    lamp = on.branch, big = on.goldUrn, second = on.needle, small = on.goldBall, gate = gates.pylon,
    arch = { wall = MARBLE, trim = WHITE, key = GOLD, wide = { 24, 42, 1.4 }, flat = 0.5 } },
  { -- the old bridge of stone
    road = 'street', inner = wall('balus'), foot = PALE, cap = PALE, post = STONE, top = STONE, stone = STONE,
    lamp = on.lantern, big = on.urn, small = on.ball, gate = gates.pylon, arch = { wall = BLOCK, trim = STONE, key = STONE, wide = { 15, 26, 0.8 }, flat = 1 } },
  { -- red bricks
    road = 'road', inner = { BRICK, 0, 0.5, 2 }, foot = PALE, cap = PALE, post = BRICK, top = STONE,
    lamp = on.twins, big = on.trough, small = on.cone, gate = gates.castle, between = between.brick,
    arch = { wall = BRICK, trim = STONE, key = STONE, wide = { 12, 20, 0.45 }, flat = 1 } },
  { -- wood
    road = 'plank', inner = { WOOD, 0, 0.5, 2 }, foot = { WOOD, 0.5, 0.875, 2 }, cap = { WOOD, 0.02, 0.1, 2 }, side = { WOOD, 0.14, 0.24, 2 }, post = WOOD, top = BROWN,
    lamp = on.woodLamp, big = on.barrel, small = on.roof, gate = gates.wheel, between = between.timber, under = trestle },
  { -- the bridge of light
    road = 'night_road', inner = wall('tech'), foot = plain(WHITE), cap = plain(WHITE), post = WHITE, top = WHITE, lines = { { NEON, 0.05 }, { PINK, 0.8 }, { NEON } },
    lamp = on.blade, big = on.cube, second = on.moon, small = on.stub, gate = gates.crystal, between = between.night, under = glasses, light = '0.62 0.84 1 1' },
  { -- the Japanese garden
    road = 'slab', inner = wall('lattice'), foot = plain(RED), cap = plain(RED), post = RED, top = IRON,
    lamp = on.paper, big = on.fire, second = on.cherry, small = on.onion, gate = gates.temple, between = between.garden, under = stilts },
}

-- Chequers across the road, from s0 to s1 metres of the way
local function startLine(b, s0, s1)
  local function row(s)
    local i = 2
    while i < #b.list and b.list[i].s < s do i = i + 1 end
    local p, q = b.list[i - 1], b.list[i]
    local t, out = (s - p.s) / max(0.01, q.s - p.s), {}
    for k = 1, 5 do
      local c, d = p.road[k], q.road[k]
      out[k] = { blend(p.x + p.nx * c.off, q.x + q.nx * d.off, t), blend(p.y + p.ny * c.off, q.y + q.ny * d.off, t), blend(c.z, d.z, t) + b.lift + 0.015 }
    end
    return out
  end
  local a, c = row(s0), row(s1)
  local size = (s1 - s0) * 4 -- metres of the road in one picture
  local wide = sqrt((a[1][1] - a[5][1]) ^ 2 + (a[1][2] - a[5][2]) ^ 2)
  for k = 1, 4 do
    local u, v = (k - 1) / 4 * wide / size, k / 4 * wide / size
    quad(part(RACE), a[k], a[k + 1], c[k + 1], c[k], { u, 0.127 }, { v, 0.127 }, { v, 0.248 }, { u, 0.248 }, 0, 0, 1)
  end
end

local function build(b, look)
  local list = b.list
  for i, s in ipairs(list) do
    s.first, s.last = i == 1, i == #list
    for _, w in ipairs(SIDES) do
      local e = s[w[1]]
      e.starts = e.wall > 0 and i > 1 and list[i - 1][w[1]].wall == 0
      e.ends = e.wall > 0 and i < #list and list[i + 1][w[1]].wall == 0
      e.tall = e.wall > 0 and max(e.wall, WALL) or 0
    end
  end
  tint = look.light or WARM
  local n = max(2, floor(b.length / POST_EVERY + 0.5))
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
    local h = frameAt(list, (f.s + g.s) / 2)
    h.list = list
    for _, w in ipairs(SIDES) do
      if f[w[1]].tall > 0 then
        local x, z = pillar(f, w, look)
        local turn = k % LAMP_EVERY
        if turn == 2 then
          look.lamp(f, w, x, z)
          count = count + 1
        elseif k > 0 then
          local thing = turn ~= 0 and look.small or look.second and k % (2 * LAMP_EVERY) == 0 and look.second or look.big
          thing(f, w, x, z, k, look)
        end
      end
      if look.between then look.between(f, g, w, k, h, b) end
      if k == 0 then look.gate(frameAt(list, 0.8), w, look) end
      if k == n - 1 then look.gate(frameAt(list, b.length - 0.8), w, look) end
      emit()
    end
  end
  if look.start then
    startLine(b, 6, 7.6)
    startLine(b, b.length - 7.6, b.length - 6)
  end
  emit(true)
  local arches = (look.under or arcade)(b, look.arch)
  be:reloadCollision() -- the wheels run on the new road, and a pier is solid
  M.info = { length = floor(b.length + 0.5), height = floor(b.height + 0.5), arches = arches, lamps = count }
  log('I', 'endlessSummer', string.format('bridge: %d m long, up to %d m high, %d sections, %d meshes, %d arches, %d lamps, lift %.3f',
    M.info.length, M.info.height, #list, meshes, arches, count, b.lift))
end

-- lamps at night ------------------------------------------------------------------------------

local GLOW = { { GLASS, '1 0.72 0.40', 2500 }, { BEACON, '1 0.06 0.03', 3000 }, { BOARD, '1 1 1', 900 }, -- the board glows in the colours of its picture
  { NEON, '0.04 0.72 1', 2600 }, { PINK, '0.62 0.12 1', 2600 }, { PAPER, '1 0.46 0.16', 1300 } }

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
  for key, value in pairs({ range = 24, innerAngle = 60, outerAngle = 135, brightness = 6, color = tint, castShadows = 'false', isEnabled = 'false' }) do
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
    if not scenetree.findObject(PAPER) then loadJsonMaterialsFile(FILE) end
    if not scenetree.findObject(PAPER) then error('the game did not load ' .. FILE) end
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
