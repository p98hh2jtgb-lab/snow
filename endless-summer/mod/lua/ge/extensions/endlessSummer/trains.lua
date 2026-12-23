-- Endless Summer: the trains and lorries the jump goes over (jump.lua).
--
-- They are shapes, not vehicles, so ten of them cost no more than a bridge. Their sides are one picture with 16 cells, two in a
-- row. The picture has every cell a second time, upside down in its other half: so it is right whichever way the engine counts v.

local floor, max, min = math.floor, math.max, math.min

local M = {}

local MESH, BRIDGE = 'endlessSummer_jump_', 'endlessSummer_bridge_'
local TRAINS, SOIL, LAMP = MESH .. 'trains', MESH .. 'soil', MESH .. 'lamp'
local STONE, BLOCK, IRON, RUBBER, WHITE, WOOD = BRIDGE .. 'stone', BRIDGE .. 'block', BRIDGE .. 'iron', BRIDGE .. 'rubber', BRIDGE .. 'white', BRIDGE .. 'brown'

-- Cells of the picture, from 0
local ENDS, LORRY = 3, 15
local BOXES = { 6, 8, 7, 9, 14 } -- containers

-- Engine and wagons of each train, the next one starts again. A wagon is { kind, cell }
local TRAINS_OF = {
  { 0, { 'container', 6 }, { 'container', 14 }, { 'container', 8 } },
  { 1, { 'tank', 10 }, { 'tank', 10 }, { 'tank', 10 } },
  { 2, { 'coach', 12 }, { 'coach', 12 }, { 'coach', 12 } },
  { 0, { 'box', 4 }, { 'box', 5 }, { 'box', 4 } },
  { 1, { 'container', 9 }, { 'container', 7 }, { 'container', 8 } },
  { 2, { 'coal', 11 }, { 'coal', 11 }, { 'coal', 11 } },
  { 1, { 'coach', 13 }, { 'coach', 13 }, { 'coach', 13 } },
}
local LONG = { engine = 15, container = 12.6, box = 12.5, tank = 12, coal = 12.5, coach = 14 }
local GAP = 0.9 -- metres between two wagons

M.HIGH = { 4.3, 4.1 }   -- metres above the rails or the road: trains, lorries
M.PITCH = { 5.2, 4.7 }  -- metres from one to the next
M.DEEP = 1.25           -- metres of what carries them, below the rails

local s -- the shapes, see mesh.lua

-- Four corners of a picture: `sub` = { left, right, bottom, top } of the cell, 0 to 1
local function uvs(cell, sub)
  local column, row = cell % 2, floor(cell / 2)
  local l, r, b, t = sub and sub[1] or 0, sub and sub[2] or 1, sub and sub[3] or 0, sub and sub[4] or 1
  local function u(x) return (column + 0.002 + 0.996 * x) / 2 end
  local function v(y) return (row + 1 - 0.006 - 0.988 * y) / 16 end
  return { u(l), v(b) }, { u(r), v(b) }, { u(r), v(t) }, { u(l), v(t) }
end

-- The side of something from `a` to `b` metres along the frame, `way` 1 on the left of it, -1 on the right. mirror: its front is
-- on the right of the picture and stays in front on the left side too
local function side(f, way, off, a, b, z0, z1, cell, sub, mirror)
  local l, r = way == 1 and b or a, way == 1 and a or b
  local ua, ub, uc, ud = uvs(cell, sub)
  if mirror and way == 1 then ua, ub, uc, ud = ub, ua, ud, uc end
  s.quad(s.part(TRAINS), s.point(f, off * way, l, z0), s.point(f, off * way, r, z0), s.point(f, off * way, r, z1), s.point(f, off * way, l, z1), ua, ub, uc, ud, f.nx * way, f.ny * way, 0)
end

-- A face across: `way` 1 looks ahead. Its upper edge is `back` metres further back
local function face(f, way, along, wide, z0, z1, cell, sub, back)
  local l, up = -way * wide / 2, along - way * (back or 0)
  local ua, ub, uc, ud = uvs(cell, sub)
  s.quad(s.part(TRAINS), s.point(f, l, along, z0), s.point(f, -l, along, z0), s.point(f, -l, up, z1), s.point(f, l, up, z1), ua, ub, uc, ud, f.tx * way, f.ty * way, 0.2)
end

local function level(p, f, a, b, wide, z, up)
  local S = { 0.3, 0.5 }
  s.quad(p, s.point(f, -wide / 2, a, z), s.point(f, wide / 2, a, z), s.point(f, wide / 2, b, z), s.point(f, -wide / 2, b, z), S, S, S, S, 0, 0, up or 1)
end

local function wheel(f, off, way, along, z, r, wide)
  s.tube(s.part(IRON), { s.point(f, off * way, along, z + r), s.point(f, (off + wide) * way, along, z + r), s.point(f, (off + wide + 0.02) * way, along, z + r) }, { r, r, 0.08 }, 9, f.tx, f.ty)
end

-- What a wagon runs on, `long` metres round the middle `m`
local function chassis(f, m, long, z)
  local iron = s.part(IRON)
  s.box(iron, f, 0, m, z + 0.74, z + 0.98, 2.5, long - 0.3, 3)
  for _, d in ipairs({ -1, 1 }) do
    local c = m + d * (long / 2 - 2.3)
    for _, way in ipairs({ -1, 1 }) do
      s.box(iron, f, 1.0 * way, c, z + 0.36, z + 0.74, 0.16, 2.9, 3)
      for _, e in ipairs({ -0.95, 0.95 }) do wheel(f, 0.72, way, c + e, z, 0.46, 0.14) end
    end
    for _, way in ipairs({ -1, 1 }) do -- buffers
      s.box(iron, f, 0.8 * way, m + d * (long / 2 + 0.12), z + 0.82, z + 1.1, 0.34, 0.5, 3)
    end
  end
end

local wagons = {}

function wagons.engine(f, m, z, cell)
  local half, w, nose, low, mid, top = LONG.engine / 2, 1.45, 0.75, z + 0.9, z + 2.75, z + 4.15
  chassis(f, m, LONG.engine, z)
  s.box(s.part(IRON), f, 0, m, z + 0.3, z + 0.74, 2.3, 3.4, 3)
  local share = (mid - low) / (top - low)
  for _, way in ipairs({ -1, 1 }) do
    side(f, way, w, m - half + nose, m + half - nose, low, top, cell)
    for _, d in ipairs({ -1, 1 }) do -- the slanted ends
      local e, i = m + d * half, m + d * (half - nose)
      local right = (d * way) == -1 -- this end is on the right of the picture
      local u1, u0 = right and 1 or 0, right and 1 - nose / LONG.engine or nose / LONG.engine
      local a, b = uvs(cell, { min(u0, u1), max(u0, u1), 0, share })
      local _, _, c, g = uvs(cell, { min(u0, u1), max(u0, u1), 0, 1 })
      local _, _, h, k = uvs(cell, { min(u0, u1), max(u0, u1), 0, share })
      local outLow, inLow, inTop, outMid = right and b or a, right and a or b, right and g or c, right and h or k
      s.quad(s.part(TRAINS), s.point(f, w * way, e, low), s.point(f, w * way, i, low), s.point(f, w * way, i, top), s.point(f, w * way, e, mid), outLow, inLow, inTop, outMid,
        f.nx * way, f.ny * way, 0)
    end
  end
  for _, d in ipairs({ -1, 1 }) do
    local l = cell / 4
    face(f, d, m + d * half, 2 * w, low, mid, ENDS, { l + 0.004, l + 0.238, 0, share })
    face(f, d, m + d * half, 2 * w, mid, top, ENDS, { l + 0.004, l + 0.238, share, 1 }, nose)
    for _, off in ipairs({ -0.95, 0.95 }) do s.box(s.part(LAMP), f, off, m + d * (half + 0.02), z + 2.0, z + 2.24, 0.26, 0.08, 3) end
  end
  local roof = s.part(RUBBER)
  level(roof, f, m - half + nose, m + half - nose, 2 * w, top)
  for _, a in ipairs({ -3.6, 0, 3.6 }) do s.box(roof, f, 0, m + a, top, top + 0.22, 1.7, 2.4, 2, 1.4, 2.1) end
end

function wagons.box(f, m, z, cell)
  local half = LONG.box / 2
  chassis(f, m, LONG.box, z)
  for _, way in ipairs({ -1, 1 }) do side(f, way, 1.42, m - half, m + half, z + 0.95, z + 3.85, cell) end
  for _, d in ipairs({ -1, 1 }) do face(f, d, m + d * half, 2.84, z + 0.95, z + 3.85, ENDS, { 0.752, 0.998, 0, 1 }) end
  local roof, S = s.part(IRON), { 0.3, 0.5 }
  for _, way in ipairs({ -1, 1 }) do
    s.quad(roof, s.point(f, 1.5 * way, m - half, z + 3.85), s.point(f, 1.5 * way, m + half, z + 3.85), s.point(f, 0, m + half, z + 4.2), s.point(f, 0, m - half, z + 4.2), S, S, S, S, 0, 0, 1)
  end
end

local function container(f, m, z, cell)
  local half = 6.1
  for _, way in ipairs({ -1, 1 }) do side(f, way, 1.22, m - half, m + half, z, z + 2.6, cell) end
  for _, d in ipairs({ -1, 1 }) do face(f, d, m + d * half, 2.44, z, z + 2.6, cell, { 0.02, 0.18, 0, 1 }) end
  local ua, ub, uc, ud = uvs(cell, { 0.03, 0.97, 0.06, 0.28 })
  s.quad(s.part(TRAINS), s.point(f, -1.22, m - half, z + 2.6), s.point(f, -1.22, m + half, z + 2.6), s.point(f, 1.22, m + half, z + 2.6), s.point(f, 1.22, m - half, z + 2.6),
    ua, ub, uc, ud, 0, 0, 1)
end

function wagons.container(f, m, z, cell)
  chassis(f, m, LONG.container, z)
  s.box(s.part(RUBBER), f, 0, m, z + 0.98, z + 1.16, 2.5, LONG.container, 3)
  container(f, m, z + 1.16, cell)
end

function wagons.tank(f, m, z, cell)
  local r, half, middle, sides = 1.4, 5.6, z + 2.55, 16
  chassis(f, m, LONG.tank, z)
  local p = s.part(TRAINS)
  local function ring(k)
    local a = 2 * math.pi * k / sides
    return math.cos(a), math.sin(a)
  end
  for k = 0, sides - 1 do -- the picture goes from below over each side to the top
    local c0, s0 = ring(k - sides / 4)
    local c1, s1 = ring(k + 1 - sides / 4)
    local way = k < sides / 2 and 1 or -1
    local h0, h1 = k < sides / 2 and k or sides - k, k < sides / 2 and k + 1 or sides - k - 1
    h0, h1 = h0 / (sides / 2), h1 / (sides / 2)
    local l, rr = way == 1 and m + half or m - half, way == 1 and m - half or m + half
    local ua, ub = uvs(cell, { 0, 1, h0, h0 })
    local uc, ud = uvs(cell, { 0, 1, h1, h1 })
    s.quad(p, s.point(f, c0 * r, l, middle + s0 * r), s.point(f, c0 * r, rr, middle + s0 * r), s.point(f, c1 * r, rr, middle + s1 * r), s.point(f, c1 * r, l, middle + s1 * r), ua, ub, uc, ud,
      f.nx * (c0 + c1), f.ny * (c0 + c1), s0 + s1)
    for _, d in ipairs({ -1, 1 }) do -- the round ends
      local e, o = m + d * half, m + d * (half + 0.42)
      local uv = uvs(cell, { 0.2, 0.2, 0.75, 0.75 })
      s.quad(p, s.point(f, c0 * r, e, middle + s0 * r), s.point(f, c1 * r, e, middle + s1 * r), s.point(f, c1 * r * 0.5, o, middle + s1 * r * 0.5), s.point(f, c0 * r * 0.5, o, middle + s0 * r * 0.5),
        uv, uv, uv, uv, f.tx * d + f.nx * (c0 + c1) * 0.3, f.ty * d + f.ny * (c0 + c1) * 0.3, (s0 + s1) * 0.3)
      if k % 2 == 0 then
        local c2, s2 = ring(k + 2 - sides / 4)
        local q = 0.5 * r
        s.quad(p, s.point(f, 0, o, middle), s.point(f, c0 * q, o, middle + s0 * q), s.point(f, c1 * q, o, middle + s1 * q), s.point(f, c2 * q, o, middle + s2 * q), uv, uv, uv, uv, f.tx * d, f.ty * d, 0)
      end
    end
  end
  s.box(s.part(IRON), f, 0, m, middle + r - 0.05, middle + r + 0.2, 0.9, 0.9, 2)
  s.box(s.part(IRON), f, 0, m, z + 0.95, z + 1.3, 1.9, 2 * half - 1, 3)
end

function wagons.coal(f, m, z, cell)
  local half, top = LONG.coal / 2, z + 3.25
  chassis(f, m, LONG.coal, z)
  for _, way in ipairs({ -1, 1 }) do side(f, way, 1.42, m - half, m + half, z + 0.95, top, cell) end
  for _, d in ipairs({ -1, 1 }) do face(f, d, m + d * half, 2.84, z + 0.95, top, cell, { 0.1, 0.3, 0, 1 }) end
  local coal = s.part(RUBBER)
  for _, a in ipairs({ -0.34, 0, 0.34 }) do s.box(coal, f, 0, m + a * 2 * half, top - 0.25, top + 0.55, 2.8, 2 * half / 3, 2, 0.9, 1.4) end
end

function wagons.coach(f, m, z, cell)
  local half = LONG.coach / 2
  chassis(f, m, LONG.coach, z)
  s.box(s.part(IRON), f, 0, m, z + 0.35, z + 0.74, 2.2, 3.2, 3)
  for _, way in ipairs({ -1, 1 }) do side(f, way, 1.42, m - half, m + half, z + 0.95, z + 3.75, cell) end
  for _, d in ipairs({ -1, 1 }) do face(f, d, m + d * half, 2.84, z + 0.95, z + 3.75, cell, { 0.002, 0.03, 0, 1 }) end
  local roof, S = s.part(IRON), { 0.3, 0.5 }
  local outline = { { -1.46, 3.72 }, { -0.95, 4.08 }, { 0, 4.22 }, { 0.95, 4.08 }, { 1.46, 3.72 } }
  for i = 2, #outline do
    local a, b = outline[i - 1], outline[i]
    s.quad(roof, s.point(f, a[1], m - half, z + a[2]), s.point(f, a[1], m + half, z + a[2]), s.point(f, b[1], m + half, z + b[2]), s.point(f, b[1], m - half, z + b[2]), S, S, S, S,
      f.nx * (a[1] + b[1]) * 0.2, f.ny * (a[1] + b[1]) * 0.2, 1)
  end
end

-- What carries them: a narrow viaduct from `a` to `b` metres along the frame, its road at z. ground(x, y): the height of the ground there
local function viaduct(f, a, b, z, wide, ground)
  s.box(s.part(BLOCK), f, 0, (a + b) / 2, z - M.DEEP, z - 0.24, wide, b - a, 3)
  local n = max(1, floor((b - a) / 15 + 0.5))
  for i = 0, n do
    local along = a + 1.5 + (b - a - 3) * i / n
    local p = s.point(f, 0, along, 0)
    local low = ground(p[1], p[2]) or z - 60
    if z - M.DEEP - low > 0.3 then
      s.box(s.part(BLOCK), f, 0, along, low - 1, z - M.DEEP - 0.5, wide * 0.8, 1.5, 0)
      s.box(s.part(STONE), f, 0, along, z - M.DEEP - 0.5, z - M.DEEP, wide * 0.8, 1.7, 1, wide + 0.3, 2.4)
    end
  end
end

-- Train number `i` through the middle of the frame, z = its rails
local function train(f, i, z, ground)
  local list = TRAINS_OF[(i - 1) % #TRAINS_OF + 1]
  local long = LONG.engine
  for k = 2, #list do long = long + GAP + LONG[list[k][1]] end
  local shift = ({ -4, 5, 0, 7, -7, 3 })[(i - 1) % 6 + 1] -- they do not stand in a row like soldiers
  local front = long / 2 + shift
  viaduct(f, front - long - 5, front + 5, z, 3.1, ground)
  local a, b = front - long - 5, front + 5
  local soil, S = s.part(SOIL), 4
  s.quad(soil, s.point(f, -1.5, a, z - 0.2), s.point(f, 1.5, a, z - 0.2), s.point(f, 1.5, b, z - 0.2), s.point(f, -1.5, b, z - 0.2), { 0, a / S }, { 3 / S, a / S }, { 3 / S, b / S }, { 0, b / S }, 0, 0, 1)
  local wood = s.part(WOOD)
  for k = 0, floor((b - a) / 1.2) - 1 do level(wood, f, a + 0.4 + k * 1.2, a + 0.68 + k * 1.2, 2.4, z - 0.15) end
  for _, way in ipairs({ -1, 1 }) do s.box(s.part(IRON), f, 0.75 * way, (a + b) / 2, z - 0.2, z, 0.08, b - a, 3) end
  s.emit()
  local at = front
  for k, w in ipairs(list) do
    local kind, cell = 'engine', w
    if k > 1 then kind, cell = w[1], w[2] end
    wagons[kind](f, at - LONG[kind] / 2, z, cell)
    if k > 1 then s.box(s.part(IRON), f, 0, at + GAP / 2, z + 0.85, z + 1.05, 0.2, GAP + 0.4, 3) end
    at = at - LONG[kind] - GAP
    s.emit()
  end
end

local function lorry(f, i, z, ground)
  local shift = ({ -1.5, 1.5, 0 })[i % 3 + 1]
  if ground then
    viaduct(f, shift - 11, shift + 11, z + 0.2, 3.3, ground)
    level(s.part(STONE), f, shift - 11, shift + 11, 3.3, z)
  end
  local iron, white = s.part(IRON), s.part(WHITE)
  local trailer = shift - 1.6
  container(f, trailer, z + 1.32, BOXES[(i - 1) % #BOXES + 1])
  s.box(iron, f, 0, trailer, z + 0.95, z + 1.32, 1.3, 12.1, 3)
  face(f, -1, trailer - 6.12, 2.44, z + 1.32, z + 3.92, LORRY, { 0.505, 0.745, 0, 1 })
  for _, way in ipairs({ -1, 1 }) do
    for _, a in ipairs({ -4.9, -3.6, -2.3, 3.7, 5.0, 8.75 }) do wheel(f, 0.86, way, trailer + a, z, 0.52, a == 8.75 and 0.28 or 0.36) end
    s.box(iron, f, 1.05 * way, trailer + 1.2, z + 0.45, z + 0.95, 0.12, 3.4, 3)
  end
  if not ground then -- it lies about, so one sees it from below
    s.box(iron, f, 0, trailer, z + 1.2, z + 1.34, 2.4, 12.1, 3)
    for _, way in ipairs({ -1, 1 }) do s.box(iron, f, 0.5 * way, trailer, z + 0.62, z + 0.96, 0.18, 12, 3) end
    for _, c in ipairs({ -4.9, -3.6, -2.3, 3.7, 5.0, 8.75 }) do
      s.box(iron, f, 0, trailer + c, z + 0.4, z + 0.66, 1.76, 0.2, 3)
      for _, way in ipairs({ -1, 1 }) do -- the inner side of a wheel
        s.tube(iron, { s.point(f, 0.84 * way, trailer + c, z + 0.52), s.point(f, 0.87 * way, trailer + c, z + 0.52) }, { 0.06, 0.52 }, 9, f.tx, f.ty)
      end
    end
  end
  local a, b = trailer + 7.0, trailer + 9.5
  s.box(iron, f, 0, trailer + 6.4, z + 0.6, z + 0.95, 1.0, 5.6, 3)
  for _, way in ipairs({ -1, 1 }) do side(f, way, 1.24, a, b, z + 0.5, z + 3.5, LORRY, { 0.004, 0.246, 0, 1 }, true) end
  face(f, 1, b, 2.48, z + 0.5, z + 3.5, LORRY, { 0.254, 0.496, 0, 1 })
  face(f, -1, a, 2.48, z + 0.5, z + 3.5, LORRY, { 0.754, 0.996, 0, 1 })
  level(white, f, a, b, 2.48, z + 3.5)
  s.box(white, f, 0, (a + b) / 2 - 0.3, z + 3.5, z + 4.05, 2.3, 1.7, 2, 2.2, 0.4)
  for _, way in ipairs({ -1, 1 }) do s.box(s.part(LAMP), f, 0.92 * way, b + 0.03, z + 1.06, z + 1.24, 0.4, 0.06, 3) end
  s.emit()
end

-- shapes: see mesh.lua. what: 1 trains, 2 lorries. i: its number. f: a frame { x, y, tx, ty, nx, ny } in the middle, tx, ty = the way it points
-- ground(x, y): height of what is below, for the viaduct. A lorry without it stands on nothing
function M.build(shapes, what, i, f, z, ground)
  s = shapes;
  (what == 2 and lorry or train)(f, i, z, ground)
end

return M
