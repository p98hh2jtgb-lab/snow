-- Endless Summer, water: rivers, lakes and the sea get a summer colour, or become lava.
-- Only how they look, not how deep or fast they are. A car that touches lava explodes (lua/vehicle/extensions/endlessSummer/lava.lua).
--
-- The colour of water is `baseColor` times a strip of colours, `depthGradientTex`: its left end is the shore, its right
-- end is where the look goes through `depthGradientMax` metres of water. Far away the look is flat, so that is
-- much more than the depth. A brown strip cannot be tinted blue, so the water gets a strip of ours.
-- The engine reads the numbers for every frame, but the pictures only in reloadTextures().

local util = require('ge/extensions/endlessSummer/util')
local field, objectsOf = util.field, util.objectsOf

local M = { count = 0 } -- how much water has the look

local PICTURES = '/art/endlessSummer/water/es_'
local DEPTH = { River = '15', WaterBlock = '20', WaterPlane = '40' } -- metres to the right end of the strip
local REFLECT = 0.35 -- at most: a river full of grey sky has no colour of its own

-- density: how fast the ground disappears, about 1 / metres
local LOOKS = {
  { name = 'lagoon', density = '0.8', underwater = '44 150 152 240' },
  { name = 'blue', density = '1.1', underwater = '24 74 124 240' },
  { name = 'green', density = '1.4', underwater = '30 92 66 240' },
  { name = 'lava', density = '6', underwater = '214 58 8 255', lava = true },
}

-- What makes lava of it: it glows, the foam is a net of bright cracks, the ripples are wide and slow, no waves.
-- { field, value, index }. A speed keeps its sign, that is the way the river flows.
local LAVA = {
  { 'emissive', '1' }, { 'reflectivity', '0.04' }, { 'specularColor', '0.5 0.17 0.02 1' }, { 'specularPower', '12' },
  { 'foamTex', PICTURES .. 'lava_b.color.png' }, { 'overallFoamOpacity', '1.5' }, { 'foamMaxDepth', '60' },
  { 'foamAmbientLerp', '0' }, { 'foamRippleInfluence', '0.04' },
  { 'foamTexScale', '16 16', 0 }, { 'foamTexScale', '27 27', 1 }, { 'foamSpeed', 0.012, 0 }, { 'foamSpeed', 0.006, 1 },
  { 'overallRippleMagnitude', '0.6' }, { 'overallWaveMagnitude', '0' },
  { 'rippleTexScale', '6 6', 0 }, { 'rippleTexScale', '14 14', 1 }, { 'rippleTexScale', '30 30', 2 },
  { 'rippleSpeed', 0.04, 0 }, { 'rippleSpeed', 0.02, 1 }, { 'rippleSpeed', 0.008, 2 },
}

local CARS = 'endlessSummer_lava'
local WATCH = 'extensions.load("' .. CARS .. '") ' .. CARS .. '.water = true' -- the jump may have loaded it for its own lava
local hot = false -- the cars are on the watch

local saved = {} -- { id, field, value, index }

local function reload(obj) pcall(function() obj:reloadTextures() end) end

local function change(obj, name, value, index)
  local before = field(obj, name, index)
  if before == '' and not name:find('Tex$') then return end -- a number the game does not tell could not be put back
  if type(value) == 'number' then value = tostring((tonumber(before) or 0) < 0 and -value or value) end
  saved[#saved + 1] = { id = obj:getId(), field = name, value = before, index = index or 0 }
  obj:setField(name, index or 0, value)
end

function M.apply(number)
  local look = LOOKS[number]
  for class, depth in pairs(DEPTH) do
    for _, obj in ipairs(objectsOf(class)) do
      -- a waterfall is a steep river made of foam, it stays white, but not above lava
      if look.lava or not (field(obj, 'rippleTex') .. field(obj, 'foamTex')):lower():find('waterfall', 1, true) then
        change(obj, 'baseColor', '255 255 255 255')
        change(obj, 'depthGradientTex', PICTURES .. 'water_' .. look.name .. '_b.color.png')
        change(obj, 'depthGradientMax', depth)
        change(obj, 'waterFogDensity', look.density)
        change(obj, 'waterFogDensityOffset', '0')
        change(obj, 'underwaterColor', look.underwater)
        if look.lava then
          for _, l in ipairs(LAVA) do change(obj, l[1], l[2], l[3]) end
        else
          change(obj, 'reflectivity', tostring(math.min(REFLECT, tonumber(field(obj, 'reflectivity')) or REFLECT)))
        end
        reload(obj)
        M.count = M.count + 1
      end
    end
  end
  if look.lava and M.count > 0 then
    hot = true
    be:queueAllObjectLua(WATCH)
  end
end

-- A car that comes later
function M.onVehicleSpawned(veh)
  if hot and veh then veh:queueLuaCommand(WATCH) end
end

function M.revert()
  if hot then be:queueAllObjectLua('extensions.unload("' .. CARS .. '")') end
  hot = false
  local changed = {}
  for i = #saved, 1, -1 do
    local s = saved[i]
    local obj = scenetree.findObjectById(s.id)
    if obj then
      obj:setField(s.field, s.index, s.value)
      changed[s.id] = obj
    end
  end
  for _, obj in pairs(changed) do reload(obj) end
  saved, M.count = {}, 0
end

return M
