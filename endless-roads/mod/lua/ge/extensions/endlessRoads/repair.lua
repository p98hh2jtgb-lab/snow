-- Endless Roads: the repair at the start of the big jump.
--
-- A broken car that comes to the START is made whole where it is, as the game's own "Repair" does, and rolls on as fast as it came.
-- Around it for a second and a half: a column of green light, sparks, then white clouds, and a light that flashes up.
-- The column is the one the game marks its checkpoints with. `done` says that the car is whole: then the barrier in front of it opens (jump.lua).

local max, min, sin = math.max, math.min, math.sin

local M = { busy = false, done = false }

local NAME = 'endlessRoads_repair_'
local COLUMN, FOOT = 'art/shapes/interface/checkpoint_marker.dae', 'art/shapes/interface/checkpoint_marker_base.dae'
local WORK, LONG = 0.5, 1.6 -- seconds until the car is whole, and until all is over
local HIGH, WIDE = 7, 3.4   -- metres of the column
local LIGHT = 4000          -- lumens
local ROLLS = 3             -- metres per second. A slower car just stands afterwards

-- Asks the car how it is. Dents and what is broken off count together, a dead engine by itself. Untouched is 0, a hard landing some thousand.
M.ASK = "local e = damageTracker.getDamage('engine', 'engineDisabled') or damageTracker.getDamage('engine', 'engineLockedUp') or damageTracker.getDamage('engine', 'engineReducedTorque') "
  .. "if beamstate.damage > 100 or e == true then obj:queueGameEngineLua('if extensions.endlessRoads then extensions.endlessRoads.repair(' .. obj:getId() .. ') end') end"

-- Particles from everywhere on the car, away from its middle. 9 are the sparks of a crash, 70 to 72 the clouds of a nitrous purge
local function spray(kinds, count, speed, each)
  return string.format([[local all, middle = {}, v.data.refNodes[0].ref
    for _, n in pairs(v.data.nodes) do if n.cid ~= middle then all[#all + 1] = n.cid end end
    local kinds = { %s }
    for i = 1, #all > 0 and %d or 0 do obj:addParticleByNodesRelative(all[math.random(#all)], middle, %g * (0.5 + math.random()), kinds[i %% #kinds + 1], 0.4, %d) end]], kinds, count, speed, each)
end
local SPARKS, CLOUDS = spray('9', 14, -4, 6), spray('70, 71, 72', 60, -5, 1)

local id, t, whole, spark, speed, wait -- the car, seconds since it came, whether it is repaired, seconds to the next sparks, how fast it was, frames until it rolls again
local things, dark = {}, false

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

local function marker(name, shape)
  make('TSStatic', name, { shapeName = shape, collisionType = 'None', decalType = 'None', instanceColor = '0 0 0 0' }).useInstanceRenderData = true
end

local function show(name, pos, z, wide, high, alpha)
  local obj = things[name]
  obj:setPosition(vec3(pos.x, pos.y, z))
  obj:setScale(vec3(wide, wide, high))
  obj.instanceColor = ColorF(0.15, 1, 0.35, alpha):asLinear4F()
  obj:updateInstanceRenderData()
end

local function clear()
  for name in pairs(things) do
    local obj = scenetree.findObject(NAME .. name)
    if obj then obj:delete() end
  end
  things = {}
end

function M.stop()
  clear()
  id, wait, M.busy = nil, nil, false
end

-- The light is only for the eye: when something is wrong with it the car is still repaired
local function glow(work)
  if dark then return end
  local ok, err = pcall(work)
  if ok then return end
  dark = true
  log('W', 'endlessRoads', 'repair, light: ' .. tostring(err))
  clear()
end

function M.start(car)
  M.stop()
  id, t, whole, spark, speed, M.busy, M.done = car:getId(), 0, false, 0, nil, true, false
  glow(function()
    marker('column', COLUMN)
    marker('foot', FOOT)
    make('PointLight', 'light', { radius = '18', color = '0.3 1 0.45 1', castShadows = 'false', isEnabled = 'true' })
  end)
  Engine.Audio.playOnce('AudioGui', 'event:>UI>Missions>Vehicle_Recover')
end

local function mend(car)
  whole, M.done = true, true
  local v = car:getVelocity()
  if v:length() > ROLLS then speed = vec3(v.x, v.y, 0) end
  local d = car:getDirectionVector()
  car:resetBrokenFlexMesh()
  spawn.safeTeleport(car, car:getPosition(), quatFromDir(vec3(d.x, d.y, 0), vec3(0, 0, 1)), nil, nil, false, nil, true)
  car:queueLuaCommand(CLOUDS)
  Engine.Audio.playOnce('AudioGui', 'event:>UI>Missions>Checkpoint')
  guihooks.trigger('EndlessRoadsJump', { fixed = true })
end

-- The game has put the car back together
function M.onReset(car)
  if M.busy and whole and speed and car:getId() == id then wait = 2 end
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
  local z = (road or pos.z - 0.5) + 0.05
  local up, off = min(1, t / WORK), max(0, (t - WORK) / (LONG - WORK)) -- it rises, then it goes out
  glow(function()
    show('column', pos, z, WIDE * (1 + 0.5 * off), HIGH * (up * up + 0.6 * off), 0.9 * up * (1 - off))
    show('foot', pos, z, 2 * WIDE * (0.6 + 0.4 * up + 1.2 * off), 2 * WIDE, up * (1 - off))
    local light = things.light
    light:setPosition(vec3(pos.x, pos.y, z + 2.5))
    light.intensity = LIGHT * up * (1 - off) * (0.75 + 0.25 * sin(t * 40))
    light:postApply()
  end)
end

return M
