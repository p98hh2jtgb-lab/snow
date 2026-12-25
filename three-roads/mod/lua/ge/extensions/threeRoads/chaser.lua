-- Three Roads: what follows you down the track — a beach ball on Easy, a wrecking ball on Normal, a boulder on Hard.
-- The same trick as Endless Roads' cannon balls: a small mesh with its middle at its own place, moved with setPosRot. A mesh
-- that moves is only to be seen, the physics would keep it where it was. So when one comes near the car it is told to it,
-- and there push.lua (vehicle/extensions/threeRoads) shoves the parts away. Only what is near the camera is moved.
-- A turn by the angle a about an axis goes the way of the right hand. The quaternions of the game count the other way round.

local abs, cos, max, min, pi, sin, sqrt = math.abs, math.cos, math.max, math.min, math.pi, math.sin, math.sqrt

local M = {}

local NEAR = 240  -- metres from the camera in which it moves
local TOUCH = 7   -- metres from its skin to the car, below that the car is told about it
local PUSH = 'threeRoads_push'
local AWAY = 500  -- metres below everything: out of sight while it is built anew

-- lead: metres behind the car it tries to stay. speed: metres per second it may do. kg: what it gives away in a hit —
-- the beach ball is light and flies back, the boulder hardly notices. r: metres of radius.
local KINDS = {
  beach = { lead = 4.7, speed = 13, kg = 80, r = 2.2 },
  wreck = { lead = 4.1, speed = 17, kg = 600, r = 1.6 },
  boulder = { lead = 5.7, speed = 22, kg = 3000, r = 3.2 },
}

-- a random number between a and b, for the stones of the boulder
local function rand(a, b) return a + (b - a) * math.random() end

local function moveTo(obj, x, y, z, n, a)
  local s = -sin(a / 2)
  obj:setPosRot(x, y, z, n[1] * s, n[2] * s, n[3] * s, cos(a / 2))
end

-- Where a point is along and across the track: metres ahead of the build spot, and to the left
local function where(p, pos)
  local dx, dy = pos.x - p.x, pos.y - p.y
  return dx * p.tx + dy * p.ty, dy * p.tx - dx * p.ty
end

-- Height of the road at `s` metres along the track: the run-up, an arc over the gap, then the flat landing
local function roadAt(list, s)
  if s < list[1].s or s > list[#list].s then return nil end
  for i = 2, #list do
    local a, b = list[i - 1], list[i]
    if s <= b.s then return a.z + (b.z - a.z) * (s - a.s) / max(0.01, b.s - a.s) end
  end
end

local function height(p, s)
  if s <= p.lip then return roadAt(p.run, s) or p.run[#p.run].z end
  if s >= p.first then return p.surface(s - p.first, 0) end
  local t = (s - p.lip) / max(0.01, p.first - p.lip)
  return p.top + (p.landZ - p.top) * t + p.gap * 0.24 * t * (1 - t) -- it flies the gap too
end

-- shapes: see mesh.lua. p: the track that stands, kind: 'beach', 'wreck' or 'boulder'
function M.new(shapes, prefix)
  local self = {}
  local later, kind, cfg, site, told = {}, nil, nil, nil, false
  local s, q, t = 0, 0, 0          -- where it is along and across the track, seconds running
  local startS = 0                  -- where it waits until the car has started
  local kvx, kvy, kvz = 0, 0, 0    -- what a hit gave away, in metres per second
  local offx, offy, offz = 0, 0, 0  -- where that has carried it, back to the track slowly
  local turn = 0                    -- how far it has rolled, radians
  local obj, ball = nil, nil        -- the gantry and the ball of the wrecking ball, others just obj
  local pivotL = 6                  -- metres of chain of the wrecking ball

  local function last()
    local names = shapes.names()
    local o = scenetree.findObject(names[#names])
    return o and o:getId()
  end

  -- Builds it at its start place. The meshes are soft: a wheel does not feel them
  function self.begin(p, which)
    site, kind, cfg = p, which, KINDS[which] or KINDS.beach
    s, q, t = p.start - 20, 0, 0
    startS, turn = s, 0
    kvx, kvy, kvz, offx, offy, offz = 0, 0, 0, 0, 0, 0
    told, obj, ball = false, nil, nil
    local h = height(p, s)
    local f = { x = p.x + p.tx * s, y = p.y + p.ty * s, z = h, tx = p.tx, ty = p.ty, nx = -p.ty, ny = p.tx }
    later = {}
    later[#later + 1] = function()
      if kind == 'beach' then
        shapes.from({ f.x, f.y, h + cfg.r })
        local outline = {}
        for i = 0, 12 do
          local a = pi * (i / 12 - 0.5)
          outline[i + 1] = { max(0.03, cfg.r * cos(a)), cfg.r * sin(a) }
        end
        shapes.turned(shapes.part(prefix .. 'ball'), f, 0, 0, h + cfg.r, outline, 18)
        shapes.emit(true)
        obj = last()
      elseif kind == 'boulder' then
        shapes.from({ f.x, f.y, h + cfg.r })
        shapes.stone(shapes.part(prefix .. 'rock'), f, 0, 0, h + cfg.r, cfg.r, rand, 14)
        shapes.emit(true)
        obj = last()
      else -- the wrecking ball: a mast on the verge, an arm over the road, and the ball on its chain
        local q0 = -(p.half + 1.5)
        local H = pivotL + cfg.r + 1.6
        shapes.from({ f.x, f.y, h })
        shapes.tube(shapes.part(prefix .. 'iron'),
          { shapes.point(f, q0, 0, h - 1), shapes.point(f, q0, 0, h + H) }, { 0.34, 0.22 }, 8, f.tx, f.ty)
        shapes.beam(shapes.part(prefix .. 'iron'), shapes.point(f, q0, 0, h + H),
          shapes.point(f, 0, 0, h + H), 0.28, 0.22, 4)
        shapes.box(shapes.part(prefix .. 'concrete'), f, q0, 0, h - 1, h + 0.4, 1.6, 1.6, 2)
        shapes.emit(true)
        obj = last()
        -- the ball with its chain: the origin at the pivot, so one turn swings both
        local pz = h + H
        shapes.from({ f.x, f.y, pz })
        shapes.tube(shapes.part(prefix .. 'iron'),
          { shapes.point(f, 0, 0, pz), shapes.point(f, 0, 0, pz - pivotL + cfg.r * 0.6) }, { 0.07, 0.07 }, 5, f.tx, f.ty)
        local outline = {}
        for i = 0, 10 do
          local a = pi * (i / 10 - 0.5)
          outline[i + 1] = { max(0.03, cfg.r * cos(a)), cfg.r * sin(a) }
        end
        shapes.turned(shapes.part(prefix .. 'iron'), f, 0, 0, pz - pivotL, outline, 14)
        shapes.emit(true)
        ball = last()
      end
    end
  end

  function self.finish()
    shapes.soft(true)
    for _, make in ipairs(later) do make() end
    later = {}
    shapes.soft(false)
  end

  -- The car says that it has hit one: what it gave away comes off its speed
  function self.struck(k, x, y, z)
    if not cfg then return end
    kvx, kvy, kvz = kvx - x / cfg.kg, kvy - y / cfg.kg, kvz - z / cfg.kg
  end

  -- Every frame. dt: seconds of the game, 0 while it is paused. eye: where the camera is. car: the car of the player, or nil
  function self.update(dt, eye, car)
    if not site or not cfg or not obj then return end
    local pos = car and car:getPosition()
    if not pos then return end
    local cs, cq = where(site, pos)
    if dt > 0 then
      t = t + dt
      -- it waits behind the start line until the car has set off, then it tries to stay `lead` metres behind it
      local target = cs < 2 and startS or cs - cfg.lead
      local step = cfg.speed * dt
      s = s + max(-step, min(step, target - s))
      local want = max(-(site.half - cfg.r - 0.5), min(site.half - cfg.r - 0.5, cq))
      q = q + (want - q) * min(1, dt * 3)
      offx, offy, offz = offx + kvx * dt, offy + kvy * dt, offz + kvz * dt
      local keep = max(0, 1 - dt * 0.5)
      offx, offy, offz, kvx, kvy, kvz = offx * keep, offy * keep, offz * keep,
        kvx * max(0, 1 - dt * 1.5), kvy * max(0, 1 - dt * 1.5), kvz * max(0, 1 - dt * 1.5)
      if kind ~= 'wreck' then turn = turn + cfg.speed * dt / cfg.r end
    end
    local f = { x = site.x + site.tx * s, y = site.y + site.ty * s, tx = site.tx, ty = site.ty, nx = -site.ty, ny = site.tx }
    local h = height(site, s) + cfg.r
    local x = f.x + f.nx * q + offx
    local y = f.y + f.ny * q + offy
    local z = h + offz
    if kind == 'beach' then z = z + abs(sin(t * pi / 0.45)) * 1.8 end -- it bounces
    local mesh_ = obj and scenetree.findObjectById(obj)
    local head = ball and scenetree.findObjectById(ball)
    local near = (x - eye.x) ^ 2 + (y - eye.y) ^ 2 < NEAR * NEAR
    if mesh_ and near and dt >= 0 then
      if kind == 'wreck' then
        local H = pivotL + cfg.r + 1.6 -- where the arm is above the road
        local gx = f.x + f.nx * -(site.half + 1.5)
        local gy = f.y + f.ny * -(site.half + 1.5)
        moveTo(mesh_, gx, gy, h - cfg.r + offz, { 0, 0, 1 }, 0)
        -- the ball hangs from the pivot at the end of the arm (mid-road) and swings across the road
        local swing = sin(t * 2 * pi / 2.2) * 1.0 -- radians
        local pivotX, pivotY = f.x, f.y
        local pivotZ = h - cfg.r + H + offz
        local bx = pivotX + f.nx * (pivotL * sin(swing))
        local by = pivotY + f.ny * (pivotL * sin(swing))
        local bz = pivotZ - pivotL * cos(swing)
        if head then moveTo(head, bx, by, bz, { f.tx, f.ty, 0 }, swing) end
      else
        moveTo(mesh_, x, y, z, { -site.ty, site.tx, 0 }, turn)
      end
    end
    -- the car is told about it when it is close, with the speed it has now
    local list = {}
    local function close(xx, yy, zz, r)
      return (xx - pos.x) ^ 2 + (yy - pos.y) ^ 2 + (zz - pos.z) ^ 2 < (r + TOUCH) ^ 2
    end
    local vx, vy, vz
    if dt > 0 then
      vx, vy, vz = (x - (f.x + f.nx * q)) / max(dt, 1e-3) + kvx, (y - (f.y + f.ny * q)) / max(dt, 1e-3) + kvy, kvz
    else
      vx, vy, vz = kvx, kvy, kvz
    end
    local cz = z
    if close(x, y, cz, cfg.r) then
      list[1] = string.format('1,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%d', x, y, cz, vx, vy, vz, cfg.r, cfg.kg)
    end
    if dt > 0 and (#list > 0 or told) then
      told = #list > 0
      car:queueLuaCommand(string.format('if not %s then extensions.load("%s") end %s.near({%s})', PUSH, PUSH, PUSH,
        table.concat(list, ',')))
    end
  end

  function self.counts() return obj and 1 or 0, ball and 1 or 0 end

  function self.clear()
    later, kind, cfg, site, told = {}, nil, nil, nil, false
    obj, ball = nil, nil
  end

  return self
end

return M
