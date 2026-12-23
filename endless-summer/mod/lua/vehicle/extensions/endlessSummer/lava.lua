-- Endless Summer, lava: runs in every car while "Rivers and water" is Lava. The first part that touches it blows the car up.
--
-- To the game lava is still water, and water puts a fire out at once. So while a car burns, the game's fire
-- gets an `obj` that is never in water. A reset puts everything back.
-- The lava round the trains of the big jump is no water: there the mod tells the car with burn().

local M = { water = true } -- false: water is only water, this is here for burn()

local CHECKS = 16                 -- parts looked at per frame, in turn: a car has 300 to 2000
local GRACE = 1                   -- seconds after a spawn or reset
local BLAST_RADIUS, BLAST_MASS, BLAST_TIME = 5, -3e13, 0.2 -- as in the game's own "Explode": gravity that pushes
local FIREBALL, SMOKE, SPARKS = 31, 32, 9 -- particles of the game's own burning fuel tank

local nodes, at = {}, 0           -- in random order, so every few of them are spread over the whole car
local wait, burnt = GRACE, false
local fireFn, fireEnv             -- the game's fire while it has our `obj`, and what it had before

local dry = setmetatable({ inWater = function() return false end }, { __index = function(self, name)
  local function call(_, ...) return obj[name](obj, ...) end
  rawset(self, name, call)
  return call
end })

local function wetFire()
  if fireFn then setfenv(fireFn, fireEnv) end
  fireFn, fireEnv = nil, nil
end

local function dryFire()
  if fireFn or fire.updateGFX == nop then return end -- nothing in it that burns
  fireFn, fireEnv = fire.updateGFX, getfenv(fire.updateGFX)
  setfenv(fireFn, setmetatable({ obj = dry }, { __index = fireEnv, __newindex = fireEnv }))
end

local function blast()
  local pos = obj:getPosition()
  local size = math.max(obj:getInitialLength(), obj:getInitialWidth(), obj:getInitialHeight()) / 6
  -- always below the car, also when it lies on its roof, so it flies up and out
  local center = vec3(pos.x + math.random() * 0.25 - 0.125, pos.y + math.random() * 0.25 - 0.125, pos.z - obj:getInitialHeight() / 2 - 0.8)
  beamstate.addPlanet(center, BLAST_RADIUS, BLAST_MASS * size, BLAST_TIME)
end

local function show(node)
  local middle = v.data.refNodes[0].ref
  if middle == node then middle = v.data.refNodes[0].back end
  obj:addParticleByNodesRelative(node, middle, 0, FIREBALL, 0.5, 10)
  obj:addParticleByNodesRelative(node, middle, 0, SMOKE, 0, 1)
  obj:addParticleByNodesRelative(node, middle, 0, SPARKS, 0.5, 100)
  sounds.playSoundOnceFollowNode('event:>Vehicle>Fire>Fire_Ignition', node, 3)
end

local function explode(node)
  burnt = true
  log('I', 'endlessSummer', 'this car fell into the lava')
  -- one by one: a trailer or a barrel may lack what one of them needs
  for name, effect in pairs({ blast = blast, fire = dryFire, fuel = fire.explodeVehicle, parts = beamstate.breakAllBreakgroups, show = show }) do
    local ok, err = pcall(effect, name == 'show' and node or nil)
    if not ok then log('W', 'endlessSummer', 'lava, ' .. name .. ': ' .. tostring(err)) end
  end
end

function M.updateGFX(dt)
  if burnt or not M.water then return end
  wait = wait - dt
  if wait > 0 then return end
  for _ = 1, math.min(CHECKS, #nodes) do
    at = at % #nodes + 1
    if obj:inWater(nodes[at]) then return explode(nodes[at]) end
  end
end

-- The car lies in lava that is no water
function M.burn()
  if not burnt and nodes[1] then explode(nodes[1]) end
end

function M.onReset()
  wetFire()
  wait, burnt = GRACE, false
end

function M.onExtensionLoaded()
  nodes = {}
  if controller.getController('playerController') then return end -- somebody on foot
  for _, node in pairs(v.data.nodes or {}) do
    table.insert(nodes, math.random(#nodes + 1), node.cid)
  end
end

M.onExtensionUnloaded = wetFire

return M
