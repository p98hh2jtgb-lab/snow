-- Endless Roads: shapes for the engine's ProceduralMesh objects, used by the bridge and the jump.
--
-- A shape is put together from faces, boxes, beams and round bars, each in the list of its material. emit() hands the lists
-- to the engine. More than some 20000 triangles in one object hang the game, so there are many small ones.

local abs, cos, floor, huge, max, pi, sin, sqrt = math.abs, math.cos, math.floor, math.huge, math.max, math.pi, math.sin, math.sqrt

local M = {}

local FULL = 6000 -- triangles of one mesh. A part of 1000 more at once is still far from what hangs the game

M.SPOT = { 0.3, 0.5 } -- of the picture of the stone, without joints. A plain colour does not care.
local SPOT = M.SPOT

-- prefix: of the names of the objects. tiled: { [material] = metres of a wall in one picture }.
-- grain: the materials whose picture always runs along a beam, { [material] = true }
function M.new(prefix, tiled, grain)
  grain = grain or {}
  local self, names = {}, {}
  local parts, triangles, origin, soft, warp = {}, 0, nil, false, nil
  local group, groups = nil, {} -- what is built now, and the names of the meshes of each group

  local function part(material)
    local p = parts[material]
    if not p then
      p = { verts = {}, uvs = {}, normals = {}, faces = {}, material = material }
      parts[material] = p
    end
    return p
  end

  -- Points are { x, y, z }. A face has four corners in a row round it, uv is { u, v } for each. It looks where (ox, oy, oz) points.
  -- The engine wants the corners clockwise, seen from the side that shows. na to nd: a normal for each corner, for a face that is part of something round.
  local function face(p, a, b, c, d, ua, ub, uc, ud, ox, oy, oz, na, nb, nc, nd)
    local e1x, e1y, e1z, e2x, e2y, e2z = c[1] - a[1], c[2] - a[2], c[3] - a[3], d[1] - b[1], d[2] - b[2], d[3] - b[3]
    local nx, ny, nz = e1y * e2z - e1z * e2y, e1z * e2x - e1x * e2z, e1x * e2y - e1y * e2x
    local size = sqrt(nx * nx + ny * ny + nz * nz)
    if size < 1e-9 then return end
    if nx * ox + ny * oy + nz * oz > 0 then b, d, ub, ud, nb, nd = d, b, ud, ub, nd, nb else size = -size end
    local v, u, n, f = p.verts, p.uvs, p.normals, p.faces
    local i, k = #v, #n
    if na then -- a steep face with a corner that looks away from it would be dark: it is flat
      for _, q in ipairs({ na, nb, nc, nd }) do if (q[1] * nx + q[2] * ny + q[3] * nz) / size < 0.05 then na = nil break end end
    end
    if na then
      for _, q in ipairs({ na, nb, nc, nd }) do n[#n + 1] = { x = q[1], y = q[2], z = q[3] } end
    else
      n[k + 1] = { x = nx / size, y = ny / size, z = nz / size }
    end
    for _, q in ipairs({ a, b, c, d }) do v[#v + 1] = { x = q[1] - origin[1], y = q[2] - origin[2], z = q[3] - origin[3] } end
    for _, q in ipairs({ ua, ub, uc, ud }) do u[#u + 1] = { u = q[1], v = q[2] } end
    for _, q in ipairs({ 0, 1, 2, 0, 2, 3 }) do f[#f + 1] = { v = i + q, u = i + q, n = na and k + q or k } end
    triangles = triangles + 2
  end

  -- A triangle that looks up, each corner { point, uv, normal }
  function self.tri(p, a, b, c)
    if (b[1][1] - a[1][1]) * (c[1][2] - a[1][2]) - (b[1][2] - a[1][2]) * (c[1][1] - a[1][1]) > 0 then b, c = c, b end
    local i = #p.verts
    local ux, uy, uz, vx, vy, vz = c[1][1] - a[1][1], c[1][2] - a[1][2], c[1][3] - a[1][3], b[1][1] - a[1][1], b[1][2] - a[1][2], b[1][3] - a[1][3]
    local nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
    local size = max(1e-9, sqrt(nx * nx + ny * ny + nz * nz))
    for k, q in ipairs({ a, b, c }) do
      local m = q[3]
      if (m[1] * nx + m[2] * ny + m[3] * nz) / size < 0.05 then m = { nx / size, ny / size, nz / size } end
      p.verts[i + k] = { x = q[1][1] - origin[1], y = q[1][2] - origin[2], z = q[1][3] - origin[3] }
      p.normals[#p.normals + 1] = { x = m[1], y = m[2], z = m[3] }
      p.uvs[#p.uvs + 1] = { u = q[2][1], v = q[2][2] }
      p.faces[#p.faces + 1] = { v = i + k - 1, u = #p.uvs - 1, n = #p.normals - 1 }
    end
    triangles = triangles + 1
  end

  local function quad(p, a, b, c, d, ua, ub, uc, ud, ox, oy, oz, na, nb, nc, nd)
    if not warp then return face(p, a, b, c, d, ua, ub, uc, ud, ox, oy, oz, na, nb, nc, nd) end
    local v = warp({ ox, oy, oz }, true)
    face(p, warp(a), warp(b), warp(c), warp(d), ua, ub, uc, ud, v[1], v[2], v[3], na and warp(na, true), na and warp(nb, true), na and warp(nc, true), na and warp(nd, true))
  end

  -- Everything from now on is turned about a level axis across the frame, through the point `along` metres ahead at the height z.
  -- angle: how far its front goes up. Without a frame it is over
  function self.tilt(f, along, z, angle)
    if not f then
      warp = nil
      return
    end
    local x, y, c, s = f.x + f.tx * along, f.y + f.ty * along, cos(angle), sin(angle)
    warp = function(q, way)
      local dx, dy, dz = q[1] - (way and 0 or x), q[2] - (way and 0 or y), q[3] - (way and 0 or z)
      local ahead, side = dx * f.tx + dy * f.ty, dx * f.nx + dy * f.ny
      local a, h = ahead * c - dz * s, ahead * s + dz * c
      local r = { f.tx * a + f.nx * side, f.ty * a + f.ny * side, h }
      if not way then r[1], r[2], r[3] = r[1] + x, r[2] + y, r[3] + z end
      return r
    end
  end

  -- Four sides between two rings of four corners { left front, right front, right back, left back }. The faces look away from the middle.
  -- `ends`: 1 closes the first ring, 2 the second, 3 both. `long`: the picture runs on from ring to ring, else it stands upright
  local function hull(p, low, high, ends, long)
    local mx, my, mz = 0, 0, 0
    for i = 1, 4 do
      mx, my, mz = mx + (low[i][1] + high[i][1]) / 8, my + (low[i][2] + high[i][2]) / 8, mz + (low[i][3] + high[i][3]) / 8
    end
    local tile = tiled[p.material]
    local function far(a, b) return sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2) / tile end
    for i = 1, 4 do
      local k = i % 4 + 1
      local a, b, c, d = low[i], low[k], high[k], high[i]
      local ox, oy, oz = (a[1] + b[1] + c[1] + d[1]) / 4 - mx, (a[2] + b[2] + c[2] + d[2]) / 4 - my, (a[3] + b[3] + c[3] + d[3]) / 4 - mz
      if not tile then
        quad(p, a, b, c, d, SPOT, SPOT, SPOT, SPOT, ox, oy, oz)
      elseif long or grain[p.material] then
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

  -- A body from `a` to `b` with the outline { across, up }, a list of corners that goes once round it, open below
  local function bar(p, a, b, outline)
    local dx, dy = b[1] - a[1], b[2] - a[2]
    local l = sqrt(dx * dx + dy * dy)
    if l < 0.01 then return end
    local sx, sy, tile = -dy / l, dx / l, tiled[p.material] or 4
    local function at(q, o) return { q[1] + sx * o[1], q[2] + sy * o[1], q[3] + o[2] } end
    local round_, mid = 0, 0
    for _, o in ipairs(outline) do mid = mid + o[2] / #outline end
    for i = 2, #outline do
      local o, q = outline[i - 1], outline[i]
      local far = sqrt((o[1] - q[1]) ^ 2 + (o[2] - q[2]) ^ 2)
      local out, up = (o[1] + q[1]) / 2, (o[2] + q[2]) / 2 - mid
      quad(p, at(a, o), at(b, o), at(b, q), at(a, q), { 0, round_ / tile }, { l / tile, round_ / tile }, { l / tile, (round_ + far) / tile }, { 0, (round_ + far) / tile }, sx * out, sy * out, up)
      round_ = round_ + far
    end
    for i = 1, floor(#outline / 2) - 1 do -- its ends, for an outline that is the same on both sides
      local o1, o2, o3, o4 = outline[i], outline[#outline + 1 - i], outline[#outline - i], outline[i + 1]
      local function uv(o) return { o[1] / tile, o[2] / tile } end
      quad(p, at(a, o1), at(a, o2), at(a, o3), at(a, o4), uv(o1), uv(o2), uv(o3), uv(o4), -dx, -dy, 0)
      quad(p, at(b, o1), at(b, o2), at(b, o3), at(b, o4), uv(o1), uv(o2), uv(o3), uv(o4), dx, dy, 0)
    end
  end

  -- A round bar through points, `r` its radius or one for each point. (sx, sy) is level and across the whole bar.
  -- long: a picture runs along it, the one of a beam
  local function tube(p, points, r, sides, sx, sy, long)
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
        if warp then
          local at, way = warp(rings[i][k]), warp({ nx, ny, nz }, true)
          rings[i][k] = { at[1], at[2], at[3], way[1], way[2], way[3] }
        end
      end
    end
    local v, n = p.verts, p.normals
    local tile, run = long and tiled[p.material], { 0 } -- run: how many pictures there are from the first point to each
    for i = 2, tile and #points or 1 do
      local a, b = points[i - 1], points[i]
      run[i] = run[i - 1] + sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2) / tile
    end
    for i = 2, #rings do
      for k = 0, sides - 1 do
        local a, b, c, d = rings[i - 1][k], rings[i - 1][(k + 1) % sides], rings[i][(k + 1) % sides], rings[i][k]
        local first, at = #n, #v
        local ua, ub, uc, ud = SPOT, SPOT, SPOT, SPOT
        if tile then -- the picture runs along the bar, and once round it
          local u0, u1, v0, v1 = run[i - 1], run[i], k / sides, (k + 1) / sides
          ua, ub, uc, ud = { u0, v0 }, { u0, v1 }, { u1, v1 }, { u1, v0 }
        end
        face(p, a, b, c, d, ua, ub, uc, ud, a[4] + c[4], a[5] + c[5], a[6] + c[6])
        if #v > at then -- round, not with edges: a normal of its own for each corner
          n[first + 1] = nil
          for j = at + 1, #v do
            local best, dist = a, huge
            for _, q in ipairs({ a, b, c, d }) do
              local away = abs(q[1] - origin[1] - v[j].x) + abs(q[2] - origin[2] - v[j].y) + abs(q[3] - origin[3] - v[j].z)
              if away < dist then best, dist = q, away end
            end
            n[#n + 1] = { x = best[4], y = best[5], z = best[6] }
          end
          for j = #p.faces - 5, #p.faces do p.faces[j].n = first + p.faces[j].v - at end
        end
      end
    end
  end

  -- What is built so far, for the engine
  local function lists()
    local list = {}
    for _, p in pairs(parts) do if #p.faces > 0 then list[#list + 1] = p end end
    table.sort(list, function(a, b) return a.material < b.material end)
    parts, triangles = {}, 0
    return list
  end

  -- Hands it over
  local function emit(all)
    if triangles == 0 or not all and triangles < FULL then return end
    local list = lists()
    local name = prefix .. #names + 1
    local old = scenetree.findObject(name)
    if old then old:delete() end
    local obj = createObject('ProceduralMesh')
    obj.canSave = false
    obj:registerObject(name)
    if soft then obj:setField('collisionType', 0, 'None') end
    scenetree.MissionGroup:addObject(obj)
    names[#names + 1] = name
    if group then
      groups[group] = groups[group] or {}
      table.insert(groups[group], name)
    end
    obj:createMesh({ list })
    obj:setPosition(vec3(origin[1], origin[2], origin[3]))
    coroutine.yield()
  end

  -- The same into a mesh that is there: it shows this instead of what it showed before. For what moves
  function self.into(obj)
    if triangles == 0 then return end
    obj:createMesh({ lists() })
    obj:setPosition(vec3(origin[1], origin[2], origin[3]))
  end

  -- A lump with six sides or more, half of it in the ground. along, off, z: the middle, r: its radius. rand(a, b): a number between them
  local STONE = { { 0.95, -0.55 }, { 1.05, 0.05 }, { 0.72, 0.52 }, { 0.2, 0.7 } }
  local function stone(p, f, off, along, z, r, rand, sides)
    sides = sides or 6
    local turn, tile, at = rand(0, 6), tiled[p.material] or 5, {}
    for i, o in ipairs(STONE) do
      at[i] = {}
      for k = 0, sides - 1 do
        local a, far = turn + 2 * pi * (k + 0.25 * (i % 2)) / sides, r * o[1] * rand(0.8, 1.2)
        at[i][k] = point(f, off + far * cos(a), along + far * sin(a), z + r * (o[2] + rand(-0.08, 0.08)))
      end
    end
    local mid = point(f, off, along, z)
    for i = 2, #STONE do
      for k = 0, sides - 1 do
        local m = (k + 1) % sides
        local a, b, c, d = at[i - 1][k], at[i - 1][m], at[i][m], at[i][k]
        local u0, u1 = (k + turn) * r / tile, (k + 1 + turn) * r / tile
        quad(p, a, b, c, d, { u0, a[3] / tile }, { u1, b[3] / tile }, { u1, c[3] / tile }, { u0, d[3] / tile },
          (a[1] + c[1]) / 2 - mid[1], (a[2] + c[2]) / 2 - mid[2], (a[3] + c[3]) / 2 - mid[3] + (i == #STONE and r or 0))
      end
    end
    local c = at[#STONE]
    for k = 1, sides - 3, 2 do quad(p, c[0], c[k], c[k + 1], c[(k + 2) % sides], { 0, 0 }, { 0.05, 0 }, { 0.05, 0.05 }, { 0, 0.05 }, 0, 0, 1) end
  end

  -- A picture that stands in the air: its middle, the ways to its right and up { x, y, z }, half its size, its cell { left, top, right, bottom }
  -- from 0 to 1, and how far it is turned. It looks to where right x up points
  local function card(p, mid, right, up, w, h, cell, turn)
    local c, s = cos(turn or 0), sin(turn or 0)
    local function corner(i, k)
      local x, y = i * w * c - k * h * s, i * w * s + k * h * c
      return { mid[1] + right[1] * x + up[1] * y, mid[2] + right[2] * x + up[2] * y, mid[3] + right[3] * x + up[3] * y }
    end
    quad(p, corner(-1, -1), corner(1, -1), corner(1, 1), corner(-1, 1), { cell[1], cell[4] }, { cell[3], cell[4] }, { cell[3], cell[2] }, { cell[1], cell[2] },
      right[2] * up[3] - right[3] * up[2], right[3] * up[1] - right[1] * up[3], right[1] * up[2] - right[2] * up[1])
  end

  -- A round thing from its outline: { radius, height } from below, `size` times as big
  local function turned(p, f, off, along, z, outline, sides, size)
    local points, r = {}, {}
    for i, o in ipairs(outline) do points[i], r[i] = point(f, off, along, z + o[2] * (size or 1)), o[1] * (size or 1) end
    tube(p, points, r, sides, f.nx, f.ny)
  end

  -- A flag in the wind on a pole. which: 1 red and white, 2 chequered, 3 yellow and black, 4 blue and white
  -- p: the list of the material with the picture of the flags, pole: the one of the pole
  local function flag(p, pole, f, off, along, z, tall, which, wide, high)
    local u0 = (which - 1) / 4 + 0.004
    tube(pole, { point(f, off, along, z), point(f, off, along, z + tall) }, { 0.035, 0.02 }, 5, f.nx, f.ny)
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

  -- Puts what is not yet with the engine there, and starts again at `p`: the corners are kept as metres from it
  function self.from(p)
    emit(true)
    origin = p
  end
  function self.origin() return origin end
  function self.names() return names end
  -- What is built from now on is only to be seen, a car drives through it. Hands over what came before
  function self.soft(on)
    emit(true)
    soft = on
  end
  function self.count() return #names end
  -- What is built from now on belongs together, for meter.lua. Hands over what came before
  function self.group(name)
    emit(true)
    group = name
  end
  function self.of(name) return groups[name] or {} end

  -- Takes everything away. What was solid stays solid until be:reloadCollision(). Returns whether there was anything
  function self.clear()
    local stood = #names > 0
    for _, name in ipairs(names) do
      local obj = scenetree.findObject(name)
      if obj then obj:delete() end
    end
    names, parts, triangles, origin, soft, warp = {}, {}, 0, nil, false, nil
    group, groups = nil, {}
    return stood
  end

  self.part, self.quad, self.hull, self.point, self.ring, self.box, self.beam, self.tube, self.turned, self.flag, self.bar, self.stone, self.card, self.emit =
    part, quad, hull, point, ring, box, beam, tube, turned, flag, bar, stone, card, emit
  return self
end

return M
