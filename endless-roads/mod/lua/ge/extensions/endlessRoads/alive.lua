-- Endless Roads: what moves beside the jump: cannons that turn to the car and shoot balls at it, the barrier at the start, and smoke that rises.
--
-- Each of them is a small mesh with its middle at its own place, so it is moved and turned with one call, as the game moves its arrows. A mesh that moves is only to be
-- seen, the physics of the game would keep it where it was. So a ball that comes near the car is told to the car, and there push.lua
-- (vehicle/extensions/endlessRoads) pushes its parts away. Only what is near the camera moves.
--
-- A turn by the angle a about an axis goes the way of the right hand. The quaternions of the game count the other way round.

local abs, atan2, cos, max, min, pi, sin, sqrt = math.abs, math.atan2, math.cos, math.max, math.min, math.pi, math.sin, math.sqrt

local M = {}

local NEAR = 240        -- metres from the camera in which something moves
local TOUCH = 7         -- metres from the skin of a thing to the car, below that the car is told about it
local SMOKE = { 'BNGP_51', 'BNGP_52' } -- small and medium black smoke of a burning car
local MOST_SMOKE = 2    -- each column of it covers much of the screen, and that costs frame time
local GRAVITY = 9.81
local PUSH = 'endlessRoads_push'

M.BALL = 0.9            -- metres, radius of a cannon ball
local WEIGHT = 700      -- kg of one
local SHOT = 31         -- metres per second
local BALLS = 3         -- of each cannon
local AGAIN = 1.3       -- seconds between two shots
local LIFE = 9          -- seconds until a ball is back in its cannon
local KICK, KICKED = 0.75, 0.9 -- metres a cannon jumps back when it shoots, and seconds until it stands where it was
local FIRE = 0.09       -- seconds one sees the fire
local AWAY = 500        -- metres below everything: there the fire waits, and the barrier while the physics are read anew

-- All smoke there is: { name of its emitter, x, y, z }. Out of sight it rises far below
local columns, shown = {}, true
function M.showSmoke(on)
  shown = on
  local any = false
  for _, s in ipairs(columns) do
    local obj = scenetree.findObject(s[1])
    if obj then
      any = true
      obj:setPosition(vec3(s[2], s[3], s[4] - (on and 0 or AWAY)))
    end
  end
  return any
end

local function moveTo(obj, x, y, z, n, a)
  local s = -sin(a / 2)
  obj:setPosRot(x, y, z, n[1] * s, n[2] * s, n[3] * s, cos(a / 2))
end

-- shapes: see mesh.lua. All of it goes with shapes.clear(), but for the smoke, which goes with clear() here
function M.new(shapes, prefix)
  local self = {}
  local cannons, balls, smokes, later, arms, told = {}, {}, {}, {}, {}, false

  local function last() -- the mesh just made
    local names = shapes.names()
    local obj = scenetree.findObject(names[#names])
    return obj and obj:getId()
  end

  -- A cannon that turns to the car and shoots. c: the point it turns about. look: the level angle its barrel was built at, from x to y. mouth: metres from c to its end.
  -- make(), ball(radius), fire(): build it, a ball round c, and the fire at its end. sees(x, y): whether it shoots at a car there. floor(x, y): height of the ground there, or nil.
  -- bounce(x, y, z, vx, vy, radius): the speed of a ball after what stands beside the road
  function self.cannon(o)
    later[#later + 1] = function()
      shapes.from(o.c)
      o.make()
      shapes.emit(true)
      o.id, o.wait, o.turn, o.shot, o.balls = last(), 0.4, 0, 99, {}
      shapes.from(o.c)
      o.fire()
      shapes.emit(true)
      o.flame = last()
      for _ = 1, BALLS do
        shapes.from(o.c)
        o.ball(M.BALL)
        shapes.emit(true)
        local b = { id = last(), k = #balls + 1, t = nil, home = o.c, floor = o.floor, bounce = o.bounce }
        balls[b.k], o.balls[#o.balls + 1] = b, b
      end
      cannons[#cannons + 1] = o
      self.hide(o)
    end
  end

  -- An arm of a barrier. c: the point it turns about. axis: level, along the way. way: 1 or -1, which way round it goes up. make(): builds it as it lies
  function self.arm(o)
    later[#later + 1] = function()
      shapes.from(o.c)
      o.make()
      shapes.emit(true)
      o.id = last()
      arms[#arms + 1] = o
    end
  end

  -- away: out of sight and out of the way, far below
  function self.raise(angle, away)
    for _, o in ipairs(arms) do
      local obj = scenetree.findObjectById(o.id)
      if obj then moveTo(obj, o.c[1], o.c[2], o.c[3] - (away and AWAY or 0), o.axis, angle * o.way) end
    end
  end

  function self.hide(o)
    local flame = scenetree.findObjectById(o.flame)
    if flame then flame:setPosition(vec3(o.c[1], o.c[2], o.c[3] - AWAY)) end
    o.burns = false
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
      obj:setPosition(vec3(c[1], c[2], c[3] - (shown and 0 or AWAY)))
      columns[#columns + 1] = { name, c[1], c[2], c[3] }
    end)
    if not ok then
      log('W', 'endlessRoads', 'smoke: ' .. tostring(err))
      for _ = #smokes + 1, MOST_SMOKE do smokes[#smokes + 1] = false end -- no more tries
    end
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
    local m = o.mouth - 0.5
    ball.t, ball.x, ball.y, ball.z = 0, c[1] + dx / far * m, c[2] + dy / far * m, c[3] + up * m / SHOT
    ball.vx, ball.vy, ball.vz = dx / far * SHOT, dy / far * SHOT, up
    ball.axis, ball.turn = { -dy / far, dx / far, 0 }, 0
    o.wait, o.shot = AGAIN, 0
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
      local k = max(0, 1 - 0.35 * dt) -- it rolls, and down the waves
      local ax, ay = b.floor(b.x + 0.5, b.y), b.floor(b.x, b.y + 0.5)
      b.vx, b.vy = b.vx * k - (ax and ax - ground or 0) * 2 * GRAVITY * 0.7 * dt, b.vy * k - (ay and ay - ground or 0) * 2 * GRAVITY * 0.7 * dt
    end
    b.vx, b.vy = b.bounce(b.x, b.y, b.z, b.vx, b.vy, M.BALL)
  end

  -- The car says that a ball has hit it: what the ball has given away
  function self.struck(k, x, y, z)
    local b = balls[k]
    if b and b.t then b.vx, b.vy, b.vz = b.vx - x / WEIGHT, b.vy - y / WEIGHT, b.vz - z / WEIGHT end
  end

  -- Every frame. dt: seconds of the game, 0 while it is paused. eye: where the camera is. car: the car of the player, or nil
  function self.update(dt, eye, car)
    if #cannons == 0 then return end
    local pos = car and car:getPosition()
    local v = car and car:getVelocity()
    local list = {}
    local function near(c) return (c[1] - eye.x) ^ 2 + (c[2] - eye.y) ^ 2 < NEAR * NEAR end
    local function close(x, y, z, r) return pos and (x - pos.x) ^ 2 + (y - pos.y) ^ 2 + (z - pos.z) ^ 2 < (r + TOUCH) ^ 2 end
    local function add(k, x, y, z, vx, vy, vz, r, m) list[#list + 1] = string.format('{%d,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%d}', k, x, y, z, vx, vy, vz, r, m) end
    for _, o in ipairs(cannons) do
      o.wait = o.wait - dt
      if pos and dt > 0 and o.sees(pos.x, pos.y) and near(o.c) then
        local want = atan2(pos.y - o.c[2], pos.x - o.c[1]) - o.look
        local off = (want - o.turn + pi) % (2 * pi) - pi
        o.turn, o.moved = o.turn + max(-3 * dt, min(3 * dt, off)), true
        if o.wait <= 0 and abs(off) < 0.5 and shoot(o, pos, v) and car then
          car:queueLuaCommand(string.format('if not %s then extensions.load("%s") end %s.sound("event:>Vehicle>Failures>engine_explode", 1)', PUSH, PUSH, PUSH))
        end
      end
      if o.shot < KICKED + 0.2 or o.moved then
        o.shot, o.moved = o.shot + dt, false
        local back = KICK * min(1, o.shot / 0.05) * max(0, 1 - o.shot / KICKED) ^ 2
        local x, y = o.c[1] - back * cos(o.look + o.turn), o.c[2] - back * sin(o.look + o.turn)
        local obj, flame = scenetree.findObjectById(o.id), scenetree.findObjectById(o.flame)
        if obj then moveTo(obj, x, y, o.c[3], { 0, 0, 1 }, o.turn) end
        if flame and o.shot < FIRE then
          moveTo(flame, x, y, o.c[3], { 0, 0, 1 }, o.turn)
          o.burns = true
        elseif o.burns then self.hide(o) end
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

  function self.counts() return #cannons, #smokes end

  function self.clear()
    for _, name in ipairs(smokes) do
      local obj = name and scenetree.findObject(name)
      if obj then obj:delete() end
      for i = #columns, 1, -1 do if columns[i][1] == name then table.remove(columns, i) end end
    end
    cannons, balls, smokes, later, arms, told = {}, {}, {}, {}, {}, false
  end

  return self
end

return M
