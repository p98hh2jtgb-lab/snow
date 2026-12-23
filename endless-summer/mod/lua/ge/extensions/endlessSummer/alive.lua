-- Endless Summer: what moves in a scene: saw blades that turn, flames that flicker, smoke that rises.
--
-- Each blade and each fire is a small mesh with its middle at its own place, so a turn is one field of the object. Only what is
-- near the camera moves. The smoke comes from the particles the game has for burning cars.

local cos, max, min, pi, sin = math.cos, math.max, math.min, math.pi, math.sin

local M = {}

local BLADE, RUST, FLAME = 'endlessSummer_jump_blade', 'endlessSummer_jump_rust', 'endlessSummer_jump_flame'
local TEETH = 26
local NEAR = 260        -- metres from the camera in which something moves
local FLICKER = 0.09    -- seconds of one look of a flame
local SMOKE = { 'BNGP_52', 'BNGP_51' } -- medium and small black smoke of a burning car
local MOST_SMOKE = 8

-- shapes: see mesh.lua. All of it goes with shapes.clear(), but for the smoke, which goes with clear() here
function M.new(shapes, prefix)
  local self = {}
  local blades, fires, smokes, later, clock = {}, {}, {}, {}, 0

  local function last() -- the mesh just made
    local names = shapes.names()
    local obj = scenetree.findObject(names[#names])
    return obj and obj:getId()
  end

  -- A round saw blade: c its middle, (ax, ay) the level way through it, r its radius, speed: turns in a second.
  -- What a car hits is a plate inside it that stands still. The blade itself comes with finish()
  function self.blade(c, ax, ay, r, speed)
    local ux, uy, thick = -ay, ax, 0.09
    local function at(a, far, side) return { c[1] + ux * far * cos(a) + ax * side, c[2] + uy * far * cos(a) + ay * side, c[3] + far * sin(a) } end
    local function uv(a, far) return { 0.5 + 0.49 * far / r * cos(a), 0.5 + 0.49 * far / r * sin(a) } end
    local plate, sides = shapes.part(RUST), 14
    for side = -1, 1, 2 do
      for k = 0, sides - 1 do
        local a, b, m = 2 * pi * k / sides, 2 * pi * (k + 1) / sides, 2 * pi * (k + 0.5) / sides
        shapes.quad(plate, at(0, 0, side * 0.05), at(a, r * 0.86, side * 0.05), at(m, r * 0.88, side * 0.05), at(b, r * 0.86, side * 0.05), { 0, 0 }, { 0.5, 0 }, { 0.5, 0.2 }, { 0.5, 0.4 }, ax * side, ay * side, 0)
        if side == 1 then shapes.quad(plate, at(a, r * 0.86, 0.05), at(b, r * 0.86, 0.05), at(b, r * 0.86, -0.05), at(a, r * 0.86, -0.05), { 0, 0 }, { 0.3, 0 }, { 0.3, 0.05 }, { 0, 0.05 }, ux * cos(m), uy * cos(m), sin(m)) end
      end
    end
    later[#later + 1] = function()
      shapes.from(c)
      local p = shapes.part(BLADE)
      for k = 0, TEETH - 1 do
        local a, b = 2 * pi * k / TEETH, 2 * pi * (k + 1) / TEETH
        local tip = a + (b - a) * 0.2 -- they lean forward
        local low = r * 0.87
        for side = -1, 1, 2 do
          shapes.quad(p, at(0, 0, side * thick), at(a, low, side * thick), at(tip, r, side * thick), at(b, low, side * thick), uv(0, 0), uv(a, low), uv(tip, r), uv(b, low), ax * side, ay * side, 0)
        end
        local function rim(a0, r0, a1, r1)
          local m = (a0 + a1) / 2
          shapes.quad(p, at(a0, r0, thick), at(a1, r1, thick), at(a1, r1, -thick), at(a0, r0, -thick), uv(a0, r0), uv(a1, r1), uv(a1, r1 * 0.98), uv(a0, r0 * 0.98), ux * cos(m), uy * cos(m), sin(m))
        end
        rim(a, low, tip, r)
        rim(tip, r, b, low)
      end
      shapes.emit(true)
      blades[#blades + 1] = { id = last(), x = c[1], y = c[2], ax = ax, ay = ay, speed = speed * 360, turn = #blades * 37 % 360 }
    end
  end

  -- A fire `high` metres high at the point c. smoke: with black smoke, as long as there are not too many
  function self.fire(c, high, smoke)
    later[#later + 1] = function()
      shapes.from(c)
      local p, w, n = shapes.part(FLAME), high * 0.29, #fires
      for k = 0, 2 do
        local a = pi * k / 3 + n
        local cell = (n + k) % 4
        local off = k * 0.12 * high * 0.3
        shapes.card(p, { c[1] - sin(a) * off, c[2] + cos(a) * off, c[3] + high / 2 - 0.1 }, { cos(a), sin(a), 0 }, { 0, 0, 1 }, w, high / 2, { cell / 4 + 0.004, 0.004, cell / 4 + 0.246, 0.496 })
      end
      shapes.emit(true)
      fires[#fires + 1] = { id = last(), x = c[1], y = c[2], t = n * 0.37 }
      if smoke then self.smoke({ c[1], c[2], c[3] + high * 0.7 }) end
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
      log('W', 'endlessSummer', 'smoke: ' .. tostring(err))
      for _ = #smokes + 1, MOST_SMOKE do smokes[#smokes + 1] = false end -- no more tries
    end
  end

  -- Every frame. eye: where the camera is
  function self.update(dt, eye)
    if #blades == 0 and #fires == 0 then return end
    clock = clock + dt
    local function near(o) return (o.x - eye.x) ^ 2 + (o.y - eye.y) ^ 2 < NEAR * NEAR end
    for _, b in ipairs(blades) do
      b.turn = (b.turn + b.speed * dt) % 360
      local obj = near(b) and scenetree.findObjectById(b.id)
      if obj then obj:setField('rotation', 0, string.format('%.5f %.5f 0 %.2f', b.ax, b.ay, b.turn)) end
    end
    for i, f in ipairs(fires) do
      f.t = f.t + dt
      if f.t > FLICKER and near(f) then
        f.t = 0
        local obj = scenetree.findObjectById(f.id)
        if obj then
          obj:setField('rotation', 0, string.format('0 0 1 %d', (i * 71 + math.floor(clock / FLICKER) * 137) % 360))
          local tall = 0.92 + 0.1 * sin(clock * 9 + i) + 0.08 * sin(clock * 23 + 2 * i)
          obj:setScale(vec3(1 + 0.06 * sin(clock * 13 + i), 1 + 0.06 * cos(clock * 13 + i), max(0.7, min(1.2, tall))))
        end
      end
    end
  end

  function self.counts() return #blades, #fires, #smokes end

  function self.clear()
    for _, name in ipairs(smokes) do
      local obj = name and scenetree.findObject(name)
      if obj then obj:delete() end
    end
    blades, fires, smokes, later, clock = {}, {}, {}, {}, 0
  end

  return self
end

return M
