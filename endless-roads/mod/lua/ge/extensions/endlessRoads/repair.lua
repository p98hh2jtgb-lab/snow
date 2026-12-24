-- Endless Roads: the repair at the start of the big jump.
--
-- A broken car that comes to the START is made whole where it is, as the game's own "Repair" does, and rolls on as fast as it came.
-- Sparks and clouds come out of the car, and the panel (app.js) shows the word REPAIRED! over the whole game. The same is shown when
-- a car that was broken is reset, or put back on the START: it is whole then too.

local M = { busy = false }

local WORK, LONG = 0.5, 3 -- seconds until the car is whole, and until all is over
local ROLLS = 3           -- metres per second. A slower car just stands afterwards

-- Asks the car how it is. Dents and what is broken off count together, a dead engine by itself. Untouched is 0, a hard landing some thousand
M.ASK = "local e = damageTracker.getDamage('engine', 'engineDisabled') or damageTracker.getDamage('engine', 'engineLockedUp') or damageTracker.getDamage('engine', 'engineReducedTorque') "
  .. "if beamstate.damage > 100 or e == true then obj:queueGameEngineLua('if extensions.endlessRoads then extensions.endlessRoads.repair(' .. obj:getId() .. ') end') end"

-- Particles from everywhere on the car, away from its middle. 9 are the sparks of a crash, 70 to 72 the clouds of a nitrous purge
local function spray(kinds, count, speed, each)
  return string.format([[local all, middle = {}, v.data.refNodes[0].ref
    for _, n in pairs(v.data.nodes) do if n.cid ~= middle then all[#all + 1] = n.cid end end
    local kinds = { %s }
    for i = 1, #all > 0 and %d or 0 do obj:addParticleByNodesRelative(all[math.random(#all)], middle, %g * (0.5 + math.random()), kinds[i %% #kinds + 1], 0.4, %d) end]], kinds, count, speed, each)
end
local SPARKS, CLOUDS = spray('9', 14, -4, 6), spray('70, 71, 72', 40, -5, 1)

local id, t, whole, spark, speed, wait -- the car, seconds since it came, whether it is repaired, seconds to the next sparks, how fast it was, frames until it rolls again

function M.stop() id, wait, speed, M.busy = nil, nil, nil, false end

function M.start(car)
  M.stop()
  id, t, whole, spark, M.busy = car:getId(), 0, false, 0, true
  Engine.Audio.playOnce('AudioGui', 'event:>UI>Missions>Vehicle_Recover')
end

-- What one sees once the car is whole
local function show(car)
  car:queueLuaCommand(CLOUDS)
  Engine.Audio.playOnce('AudioGui', 'event:>UI>Missions>Checkpoint')
  guihooks.trigger('EndlessRoadsRepair', {})
end

-- For a car that something else has put back together
function M.show(car)
  M.stop()
  id, t, whole, M.busy = car:getId(), WORK, true, true
  show(car)
end

local function mend(car)
  whole = true
  local v = car:getVelocity()
  if v:length() > ROLLS then speed = vec3(v.x, v.y, 0) end
  local d, p = car:getDirectionVector(), car:getPosition()
  car:resetBrokenFlexMesh()
  spawn.safeTeleport(car, p, quatFromDir(vec3(d.x, d.y, 0), vec3(0, 0, 1)), nil, nil, false, nil, true)
  show(car)
end

-- The game has put the car back together
function M.onReset(car)
  if M.busy and whole and speed and car:getId() == id then wait = 2 end
end

-- Every frame
function M.update(dt, car)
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
  if whole then return end
  spark = spark - dt
  if spark <= 0 then
    spark = 0.12
    car:queueLuaCommand(SPARKS)
  end
  if t >= WORK then mend(car) end
end

return M
