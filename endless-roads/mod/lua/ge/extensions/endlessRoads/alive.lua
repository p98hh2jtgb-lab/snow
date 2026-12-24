-- Endless Roads: what moves in a scene: hammers that turn or swing, fists that punch, cannons that shoot balls, and smoke that rises.
--
-- Each of them is a small mesh with its middle at its own place, so it is moved and turned with one call, as the game moves its arrows. A mesh that moves is only to be
-- seen, the physics of the game would keep it where it was. So what comes near the car is told to the car, and there push.lua
-- (vehicle/extensions/endlessRoads) pushes its parts away. Only what is near the camera moves.
--
-- A turn by the angle a about an axis goes the way of the right hand. The quaternions of the game count the other way round.

local abs, atan2, cos, floor, max, min, pi, sin, sqrt = math.abs, math.atan2, math.cos, math.floor, math.max, math.min, math.pi, math.sin, math.sqrt

local M = {}

local NEAR = 240        -- metres from the camera in which something moves
local TOUCH = 7         -- metres from the skin of a thing to the car, below that the car is told about it
local SMOKE = { 'BNGP_51', 'BNGP_52' } -- small and medium black smoke of a burning car
local MOST_SMOKE = 2    -- each column of it covers much of the screen, and that costs frame time
local GRAVITY = 9.81
local PUSH = 'endlessRoads_push'

M.BALL = 0.8            -- metres, radius of a cannon ball
local WEIGHT = 650      -- kg of one
local SHOT = 27         -- metres per second
local BALLS = 2         -- of each cannon
local AGAIN = 1.7       -- seconds between two shots
local LIFE = 7          -- seconds until a ball is back in its cannon
local OUT, BACK = 0.24, 1.3 -- seconds a fist needs to come out and to go back

-- v turned by the angle a about the axis n
local function turned(v, n, a)
  local c, s = cos(a), sin(a)
  local d = (v[1] * n[1] + v[2] * n[2] + v[3] * n[3]) * (1 - c)
  return v[1] * c + (n[2] * v[3] - n[3] * v[2]) * s + n[1] * d, v[2] * c + (n[3] * v[1] - n[1] * v[3]) * s + n[2] * d, v[3] * c + (n[1] * v[2] - n[2] * v[1]) * s + n[3] * d
end
M.turned = turned

local function moveTo(obj, x, y, z, n, a)
  local s = -sin(a / 2)
  obj:setPosRot(x, y, z, n[1] * s, n[2] * s, n[3] * s, cos(a / 2))
end

-- shapes: see mesh.lua. All of it goes with shapes.clear(), but for the smoke, which goes with clear() here
function M.new(shapes, prefix)
  local self = {}
  local movers, cannons, balls, smokes, later, clock, told = {}, {}, {}, {}, {}, 0, false

  local function last() -- the mesh just made
    local names = shapes.names()
    local obj = scenetree.findObject(names[#names])
    return obj and obj:getId()
  end

  -- A thing that moves. c: the point it turns about. make(): builds it as it stands at the angle 0. heads: what hits a car, { { x, y, z } from c, radius }.
  -- kind: 'spin' with speed (radians per second), 'swing' with angle (to each side) and time (of there and back), both about axis,
  -- or 'punch' along way { x, y, z } by `far` metres as soon as sees(x, y) says that a car is there. phase: 0 to 1, so they do not all move alike
  function self.mover(o)
    later[#later + 1] = function()
      shapes.from(o.c)
      o.make()
      shapes.emit(true)
      o.id, o.phase, o.t = last(), o.phase or 0, nil
      o.reach = 0
      for _, h in ipairs(o.heads) do o.reach = max(o.reach, sqrt(h[1][1] ^ 2 + h[1][2] ^ 2 + h[1][3] ^ 2) + h[2] + (o.far or 0)) end
      movers[#movers + 1] = o
    end
  end

  -- A cannon that turns to the car and shoots. c: the point it turns about. look: the level angle its barrel was built at, from x to y.
  -- make(), sees(x, y): as above. floor(x, y): height of the ground there, or nil. ball(): builds a ball round c
  function self.cannon(o)
    later[#later + 1] = function()
      shapes.from(o.c)
      o.make()
      shapes.emit(true)
      o.id, o.wait, o.turn, o.balls = last(), 0.4, 0, {}
      for _ = 1, BALLS do
        shapes.from(o.c)
        o.ball()
        shapes.emit(true)
        local b = { id = last(), k = #balls + 1, t = nil, home = o.c, floor = o.floor }
        balls[b.k], o.balls[#o.balls + 1] = b, b
      end
      cannons[#cannons + 1] = o
    end
  end

  -- Makes what moves, after all that stands still
  function self.finish()
    shapes.soft(true)
    for _, make in ipairs(later) do make() end
    later = {}
    shapes.soft(false)
  end

  function self.smoke(c)
    if #smokes >= MOST_SMOKE then return end
    local kind
    for _, name in ipairs(SMOKE) do kind = kind or scenetree.findObject(name) and name end
    if not kind or not scenetree.findObject('lightExampleEmitterNodeData1') then return end
    local ok, err = pcall(function()
      local name = prefix .. 'smoke_' .. #smokes + 1
      local old = scenetree.findObject(name)
      if old then old:delete() end
      local obj = createObject('ParticleEmitterNode')
      obj.canSave = false
      obj:setField('emitter', 0, kind)
      obj:setField('dataBlock', 0, 'lightExampleEmitterNodeData1')
      obj:setField('velocity', 0, '3.00') -- it throws upwards, along its own z
      obj:registerObject(name)
      scenetree.MissionGroup:addObject(obj)
      smokes[#smokes + 1] = name
      obj:setPosition(vec3(c[1], c[2], c[3]))
    end)
    if not ok then
      log('W', 'endlessRoads', 'smoke: ' .. tostring(err))
      for _ = #smokes + 1, MOST_SMOKE do smokes[#smokes + 1] = false end -- no more tries
    end
  end

  -- How far a mover is at this moment, and how fast it goes: an angle, or metres for a fist
  local function state(o)
    if o.kind == 'spin' then return o.phase * 2 * pi + o.speed * clock, o.speed end
    if o.kind == 'swing' then
      local w = 2 * pi / o.time
      return o.angle * sin(w * clock + o.phase * 2 * pi), o.angle * w * cos(w * clock + o.phase * 2 * pi)
    end
    if not o.t then return 0, 0 end
    if o.t < OUT then return o.far * o.t / OUT, o.far / OUT end
    return o.far * max(0, 1 - (o.t - OUT) / BACK), 0 -- on its way back it pushes nothing
  end

  local function shoot(o, pos, v)
    local ball
    for _, b in ipairs(o.balls) do if not b.t then ball = b break end end
    if not ball then return end
    local c, t = o.c, 0
    local dx, dy, far
    for _ = 1, 4 do -- it aims at where the car will be
      dx, dy = pos.x + v.x * t - c[1], pos.y + v.y * t - c[2]
      far = max(1, sqrt(dx * dx + dy * dy))
      t = far / SHOT
    end
    local up = max(-6, min(8, (pos.z + v.z * t + 0.5 - c[3]) / t + GRAVITY * t / 2))
    ball.t, ball.x, ball.y, ball.z = 0, c[1] + dx / far * 2, c[2] + dy / far * 2, c[3] + up * 2 / SHOT
    ball.vx, ball.vy, ball.vz = dx / far * SHOT, dy / far * SHOT, up
    ball.axis, ball.turn = { -dy / far, dx / far, 0 }, 0
    o.wait, o.shot = AGAIN, true
    return true
  end

  local function fly(b, dt)
    b.t = b.t + dt
    if b.t > LIFE then
      b.t = nil
      b.x, b.y, b.z = b.home[1], b.home[2], b.home[3]
      return
    end
    b.vz = b.vz - GRAVITY * dt
    b.x, b.y, b.z = b.x + b.vx * dt, b.y + b.vy * dt, b.z + b.vz * dt
    b.turn = b.turn + sqrt(b.vx * b.vx + b.vy * b.vy) * dt / M.BALL
    local ground = b.floor(b.x, b.y)
    if ground and b.z < ground + M.BALL and b.z > ground - 1.5 then
      b.z = ground + M.BALL
      if b.vz < 0 then b.vz = b.vz < -1.5 and -0.45 * b.vz or 0 end
      local k = max(0, 1 - 0.5 * dt) -- it rolls
      b.vx, b.vy = b.vx * k, b.vy * k
    end
  end

  -- The car says that a ball has hit it: what the ball has given away
  function self.struck(k, x, y, z)
    local b = balls[k]
    if b and b.t then b.vx, b.vy, b.vz = b.vx - x / WEIGHT, b.vy - y / WEIGHT, b.vz - z / WEIGHT end
  end

  -- Every frame. dt: seconds of the game, 0 while it is paused. eye: where the camera is. car: the car of the player, or nil
  function self.update(dt, eye, car)
    if #movers == 0 and #cannons == 0 then return end
    clock = clock + dt
    local pos = car and car:getPosition()
    local v = car and car:getVelocity()
    local list = {}
    local function near(c) return (c[1] - eye.x) ^ 2 + (c[2] - eye.y) ^ 2 < NEAR * NEAR end
    local function close(x, y, z, r) return pos and (x - pos.x) ^ 2 + (y - pos.y) ^ 2 + (z - pos.z) ^ 2 < (r + TOUCH) ^ 2 end
    local function add(k, x, y, z, vx, vy, vz, r, m) list[#list + 1] = string.format('{%d,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%d}', k, x, y, z, vx, vy, vz, r, m) end
    for i, o in ipairs(movers) do
      local c = o.c
      if o.kind == 'punch' then
        if o.t then
          o.t = o.t + dt
          if o.t > OUT + BACK + 0.4 then o.t = nil end
        elseif pos and dt > 0 and o.sees(pos.x + v.x * OUT, pos.y + v.y * OUT) then o.t = 0 end
      end
      if near(c) then
        local a, fast = state(o)
        local obj = a ~= o.was and scenetree.findObjectById(o.id)
        o.was = a
        if obj and o.way then obj:setPosition(vec3(c[1] + o.way[1] * a, c[2] + o.way[2] * a, c[3] + o.way[3] * a))
        elseif obj then moveTo(obj, c[1], c[2], c[3], o.axis, a) end
        if fast ~= 0 and close(c[1], c[2], c[3], o.reach) then
          for _, h in ipairs(o.heads) do
            local x, y, z, vx, vy, vz
            if o.way then
              x, y, z = h[1][1] + o.way[1] * a, h[1][2] + o.way[2] * a, h[1][3] + o.way[3] * a
              vx, vy, vz = o.way[1] * fast, o.way[2] * fast, o.way[3] * fast
            else
              local n = o.axis
              x, y, z = turned(h[1], n, a)
              vx, vy, vz = (n[2] * z - n[3] * y) * fast, (n[3] * x - n[1] * z) * fast, (n[1] * y - n[2] * x) * fast
            end
            if close(c[1] + x, c[2] + y, c[3] + z, h[2]) then add(-i, c[1] + x, c[2] + y, c[3] + z, vx, vy, vz, h[2], 0) end
          end
        end
      end
    end
    for _, o in ipairs(cannons) do
      o.wait = o.wait - dt
      if pos and dt > 0 and o.sees(pos.x, pos.y) and near(o.c) then
        local want = atan2(pos.y - o.c[2], pos.x - o.c[1]) - o.look
        local off = (want - o.turn + pi) % (2 * pi) - pi
        o.turn = o.turn + max(-3 * dt, min(3 * dt, off))
        local obj = scenetree.findObjectById(o.id)
        if obj then moveTo(obj, o.c[1], o.c[2], o.c[3], { 0, 0, 1 }, o.turn) end
        if o.wait <= 0 and abs(off) < 0.5 and shoot(o, pos, v) and car then
          car:queueLuaCommand(string.format('if not %s then extensions.load("%s") end %s.sound("event:>Vehicle>Failures>engine_explode", 1)', PUSH, PUSH, PUSH))
        end
      end
    end
    for _, b in ipairs(balls) do
      if b.t and dt > 0 then
        fly(b, dt)
        local obj = scenetree.findObjectById(b.id)
        if obj then moveTo(obj, b.x, b.y, b.z, b.axis, b.turn) end
        if b.t and close(b.x, b.y, b.z, M.BALL) and b.vx * b.vx + b.vy * b.vy > 4 then add(b.k, b.x, b.y, b.z, b.vx, b.vy, b.vz, M.BALL, WEIGHT) end
      end
    end
    if car and dt > 0 and (#list > 0 or told) then
      told = #list > 0
      car:queueLuaCommand(string.format('if not %s then extensions.load("%s") end %s.near({%s})', PUSH, PUSH, PUSH, table.concat(list, ',')))
    end
  end

  function self.counts() return #movers, #cannons, #smokes end

  function self.clear()
    for _, name in ipairs(smokes) do
      local obj = name and scenetree.findObject(name)
      if obj then obj:delete() end
    end
    movers, cannons, balls, smokes, later, clock, told = {}, {}, {}, {}, {}, 0, false
  end

  return self
end

return M
