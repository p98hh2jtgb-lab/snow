-- Endless Summer: the repair at the start of the big jump.
--
-- A broken car that comes to the START is made whole where it is, as the game's own "Repair" does, and rolls on as fast as it came.
-- It looks like in a comic: tools whirl round the car, then a big star bursts behind it, the word REPAIRED! jumps out above it, and gears,
-- a spanner, a nut, stars and puffs of smoke fly round it. They are cards that always look at the camera, in one mesh that is made anew
-- every frame.

local mesh = require('ge/extensions/endlessSummer/mesh')
local cos, exp, max, min, pi, sin, sqrt = math.cos, math.exp, math.max, math.min, math.pi, math.sin, math.sqrt

local M = { busy = false }

local NAME = 'endlessSummer_repair_'
local COMIC = 'endlessSummer_jump_comic'
local WORK, LONG = 0.5, 3.1 -- seconds until the car is whole, and until all is over
local GO = 0.3              -- seconds in which the cards shrink again at the end
local LIGHT = 5000          -- lumens
local ROLLS = 3             -- metres per second. A slower car just stands afterwards

-- Asks the car how it is. Dents and what is broken off count together, a dead engine by itself. Untouched is 0, a hard landing some thousand.
M.ASK = "local e = damageTracker.getDamage('engine', 'engineDisabled') or damageTracker.getDamage('engine', 'engineLockedUp') or damageTracker.getDamage('engine', 'engineReducedTorque') "
  .. "if beamstate.damage > 100 or e == true then obj:queueGameEngineLua('if extensions.endlessSummer then extensions.endlessSummer.repair(' .. obj:getId() .. ') end') end"

-- Particles from everywhere on the car, away from its middle. 9 are the sparks of a crash, 70 to 72 the clouds of a nitrous purge
local function spray(kinds, count, speed, each)
  return string.format([[local all, middle = {}, v.data.refNodes[0].ref
    for _, n in pairs(v.data.nodes) do if n.cid ~= middle then all[#all + 1] = n.cid end end
    local kinds = { %s }
    for i = 1, #all > 0 and %d or 0 do obj:addParticleByNodesRelative(all[math.random(#all)], middle, %g * (0.5 + math.random()), kinds[i %% #kinds + 1], 0.4, %d) end]], kinds, count, speed, each)
end
local SPARKS, CLOUDS = spray('9', 14, -4, 6), spray('70, 71, 72', 40, -5, 1)

-- The cells of the picture: x, y, width, height of 2048. Its lower half is the same upside down, so it is right whichever way the engine counts
local function cell(x, y, w, h) return { x / 2048, y / 2048, (x + w) / 2048, (y + h) / 2048, w / h } end
local BURST, WORD = cell(4, 35, 1016, 954), cell(1035, 4, 1001, 336)
local GEAR, WRENCH, NUT, STAR = cell(1028, 348, 332, 332), cell(1369, 348, 333, 332), cell(1710, 365, 333, 297), cell(1028, 693, 333, 321)
local PUFF, SHINE = cell(1369, 711, 333, 286), cell(1710, 688, 332, 332)

-- What flies round the car: { cell, metres to the right, metres up, metres high, turns, behind }, seen from the camera. behind: metres further away than the car
local ROUND = {
  { PUFF, -3.5, 0.2, 1.7, 0, 1.6 }, { PUFF, 3.6, 0.3, 1.9, 0, 1.6 }, { PUFF, -2.5, -0.35, 1.2, 0, 1.2 }, { PUFF, 2.7, -0.3, 1.3, 0, 1.2 },
  { GEAR, -3.3, 1.5, 1.2, 0.3, 1.4 }, { WRENCH, 3.5, 1.5, 1.35, -0.12, 1.4 }, { NUT, -4.2, 0.8, 0.8, 0.2, 1.3 }, { GEAR, 4.4, 0.8, 0.75, -0.4, 1.3 }, { NUT, 2.9, 0.75, 0.5, 0.3, 1.5 },
  { STAR, -3.5, 2.7, 0.6, 0.1, 1.5 }, { STAR, 4.2, 2.4, 0.5, -0.1, 1.5 }, { STAR, -4.4, 1.9, 0.45, 0.15, 1.5 }, { STAR, 3.6, -0.6, 0.45, 0.1, 1.1 }, { STAR, -3.9, -0.5, 0.4, -0.1, 1.1 },
}
-- Where it shines on the car: metres to the right, up, how large, seconds after which
local SHINES = { { -0.7, 0.75, 0.55, 0.15 }, { 0.8, 0.45, 0.45, 0.4 }, { 0.15, 1.05, 0.4, 0.7 }, { -0.95, 0.1, 0.4, 0.95 }, { 0.6, 0.95, 0.5, 1.25 }, { -0.3, 0.5, 0.45, 1.6 } }

local id, t, whole, spark, speed, wait -- the car, seconds since it came, whether it is repaired, seconds to the next sparks, how fast it was, frames until it rolls again
local things, dark, place = {}, false, nil -- place: where the car was when it was made whole. If it rolls on, it leaves the picture behind
local shapes = mesh.new(NAME, {})

local function make(class, name, fields)
  local old = scenetree.findObject(NAME .. name)
  if old then old:delete() end
  local obj = createObject(class)
  for key, value in pairs(fields) do obj:setField(key, 0, value) end
  obj.canSave = false
  obj:registerObject(NAME .. name)
  scenetree.MissionGroup:addObject(obj)
  things[name] = obj
  return obj
end

local function clear()
  for name in pairs(things) do
    local obj = scenetree.findObject(NAME .. name)
    if obj then obj:delete() end
  end
  things = {}
  shapes.clear()
end

function M.stop()
  clear()
  id, wait, place, M.busy = nil, nil, nil, false
end

-- The picture is only for the eye: when something is wrong with it the car is still repaired
local function show(work)
  if dark then return end
  local ok, err = pcall(work)
  if ok then return end
  dark = true
  log('W', 'endlessSummer', 'repair, picture: ' .. tostring(err))
  clear()
end

function M.start(car)
  M.stop()
  id, t, whole, spark, speed, M.busy = car:getId(), 0, false, 0, nil, true
  show(function()
    make('ProceduralMesh', 'cards', {}):setField('collisionType', 0, 'None')
    make('PointLight', 'light', { radius = '16', color = '1 0.75 0.3 1', castShadows = 'false', isEnabled = 'true' })
  end)
  Engine.Audio.playOnce('AudioGui', 'event:>UI>Missions>Vehicle_Recover')
end

local function mend(car)
  whole = true
  local v = car:getVelocity()
  if v:length() > ROLLS then speed = vec3(v.x, v.y, 0) end
  local d, p = car:getDirectionVector(), car:getPosition()
  place = { p.x, p.y, p.z }
  car:resetBrokenFlexMesh()
  spawn.safeTeleport(car, p, quatFromDir(vec3(d.x, d.y, 0), vec3(0, 0, 1)), nil, nil, false, nil, true)
  car:queueLuaCommand(CLOUDS)
  Engine.Audio.playOnce('AudioGui', 'event:>UI>Missions>Checkpoint')
end

-- The game has put the car back together
function M.onReset(car)
  if M.busy and whole and speed and car:getId() == id then wait = 2 end
end

-- From 0 to 1, a little too far and back, `time` seconds after it began
local function pop(time)
  if time <= 0 then return 0 end
  return 1 - exp(-9 * time) * cos(14 * time)
end

-- The cards of this moment round the point c
local function draw(c)
  local eye = core_camera.getPosition()
  local x, y, z = c[1] - eye.x, c[2] - eye.y, c[3] + 1 - eye.z
  local l = max(0.1, sqrt(x * x + y * y + z * z))
  local flat = max(0.05, sqrt(x * x + y * y))
  local way = { x / l, y / l, z / l }
  local right = { y / flat, -x / flat, 0 }
  local up = { right[2] * way[3], -right[1] * way[3], right[1] * way[2] - right[2] * way[1] }
  shapes.from({ c[1], c[2], c[3] })
  local p = shapes.part(COMIC)
  local late, over = t - WORK, min(1, max(0, (LONG - t) / GO))
  local size = max(0.75, min(2.5, l / 8.4)) -- so it fits the screen from every camera
  -- a card of the picture, `far` metres behind the car. high: its height
  local function card(of, a, b, high, far, turn)
    if high < 0.03 then return end
    local mid = {}
    for i = 1, 3 do mid[i] = c[i] + (right[i] * a + up[i] * b + way[i] * far) * size + (i == 3 and 0.8 or 0) end
    shapes.card(p, mid, right, up, size * high * of[5] / 2, size * high / 2, of, turn)
  end
  if late < 0 then -- it is being worked on: tools whirl round the car
    local k = min(1, t / 0.15)
    for i, of in ipairs({ WRENCH, GEAR, NUT, WRENCH, GEAR, PUFF, PUFF }) do
      local a = t * 9 + i * 2 * pi / 7
      card(of, 2.6 * cos(a), 0.5 + 0.7 * sin(a), 0.95 * k, -1.2 * sin(a), 7 * t + i)
    end
    return
  end
  card(BURST, 0, 0.85 + 0.03 * sin(late * 9), 6 * pop(late) * over * (1 + 0.015 * sin(late * 16)), 2.4, 0.05 * sin(late * 2))
  for i, r in ipairs(ROUND) do
    local s = pop(late - 0.06 - 0.02 * i)
    local out = 0.45 + 0.55 * min(1, s) + 0.03 * late
    card(r[1], r[2] * out, 1 + (r[3] - 1) * out + 0.05 * sin(late * 5 + i), r[4] * s * over, r[6], r[5] + r[5] * 5 * late * (r[1] == GEAR and 1 or 0) + 0.06 * sin(late * 6 + i))
  end
  card(WORD, 0, 2.3, 1.75 * pop(late - 0.1) * over * (1 + 0.02 * sin(late * 11)), 1.2, 0.02 * sin(late * 7))
  for _, s in ipairs(SHINES) do
    local k = (late - s[4]) / 0.5
    if k > 0 and k < 1 then card(SHINE, s[1], s[2], s[3] * sin(pi * k) * 1.4, -1.5, k * 0.8) end
  end
end

-- Every frame. road: height of the road under the car, or nil
function M.update(dt, car, road)
  if not M.busy then return end
  t = t + dt
  if t > LONG or not car or car:getId() ~= id then return M.stop() end
  if speed and not wait and t > WORK + 0.4 then wait = 1 end -- it was not told
  if wait then
    wait = wait - 1
    if wait == 0 then
      car:applyClusterVelocityScaleAdd(car:getRefNodeId(), 1, speed.x, speed.y, speed.z)
      speed, wait = nil, nil
    end
  end
  spark = spark - dt
  if not whole and spark <= 0 then
    spark = 0.12
    car:queueLuaCommand(SPARKS)
  end
  if not whole and t >= WORK then mend(car) end
  local pos = car:getPosition()
  local c = place or { pos.x, pos.y, pos.z }
  if road and not place then c[3] = min(c[3], road + 0.6) end
  show(function()
    draw(c)
    shapes.into(things.cards)
    local light = things.light
    light:setPosition(vec3(c[1], c[2], c[3] + 2.5))
    light.intensity = LIGHT * (whole and exp(-1.4 * (t - WORK)) or 0.4 * t / WORK * (0.75 + 0.25 * sin(t * 40)))
    light:postApply()
  end)
end

return M
