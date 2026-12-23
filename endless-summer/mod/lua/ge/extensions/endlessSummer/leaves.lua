-- Endless Summer: leaves that fall round the camera in autumn.
--
-- They are the engine's own precipitation, rain with few and slow drops. A drop goes through the 16 pictures of
-- a tumbling leaf. They do not collide with anything, so a few hundred cost next to nothing.

local M = {}

local FILE = '/art/endlessSummer/autumn/leaves.datablocks.json'
local PREFIX = 'endlessSummer_falling_'
local KINDS = { -- tumble: milliseconds for one turn
  { data = 'endlessSummer_leaf_gold', drops = 240, tumble = 1500 },
  { data = 'endlessSummer_leaf_rust', drops = 100, tumble = 1900 },
}
-- Speeds are per tick of the engine, there are 31 in a second: 0.05 is 1.6 m/s. The game's own rain has 0.4 to 0.5.
local FIELDS = {
  boxWidth = 44, boxHeight = 18,       -- metres round the camera
  dropSize = 0.075, splashSize = 0,    -- half of its width
  minSpeed = 0.035, maxSpeed = 0.06,
  minMass = 0.6, maxMass = 1.2,
  fadeDist = 12, fadeDistEnd = 22,
  useTurbulence = 1, maxTurbulence = 0.5, turbulenceSpeed = 0.06, -- each goes round in a circle of half a metre
  followCam = 1, useTrueBillboards = 1, useWind = 0, useLighting = 0,
  doCollision = 0, hitVehicles = 0, hitPlayers = 0, rotateWithCamVel = 0,
}

local ROOF = 40 -- metres, no leaves fall under a tunnel, bridge or roof up to this height

local wait, hidden, covered = 0, false, 0

local function each(fn)
  for _, kind in ipairs(KINDS) do
    local obj = scenetree.findObject(PREFIX .. kind.data)
    if obj then fn(obj) end
  end
end

function M.stop() each(function(obj) obj:delete() end) end

function M.start()
  M.stop()
  wait, hidden, covered = 0, false, 0
  for _, kind in ipairs(KINDS) do
    if not scenetree.findObject(kind.data) then loadJsonMaterialsFile(FILE) end -- it reads any kind of object
    if not scenetree.findObject(kind.data) then error('the game did not load ' .. FILE) end
    local obj = createObject('Precipitation')
    obj:setField('dataBlock', 0, kind.data)
    for name, value in pairs(FIELDS) do obj:setField(name, 0, tostring(value)) end
    obj:setField('dropAnimateMS', 0, tostring(kind.tumble))
    obj:setField('numDrops', 0, tostring(kind.drops))
    obj.canSave = false
    obj:registerObject(PREFIX .. kind.data)
    scenetree.MissionGroup:addObject(obj)
    obj:postApply()
    if obj.setPercentage then obj:setPercentage(1) end
  end
end

-- The engine does not light them, so they would glow at night. And it lets them fall through roofs.
function M.update(dt)
  wait = wait - dt
  if wait > 0 then return end
  wait = 0.5
  local tod = core_environment.getTimeOfDay()
  local time = tod and tonumber(tod.time)
  local night = time ~= nil and time > 0.26 and time < 0.74
  local roof = castRayStatic(core_camera.getPosition(), vec3(0, 0, 1), ROOF) < ROOF
  covered = roof and covered + 1 or 0 -- a beam that one drives under is no roof
  local hide = night or covered >= 2
  if hide == hidden then return end
  hidden = hide
  each(function(obj) obj:setHidden(hide) end)
end

return M
