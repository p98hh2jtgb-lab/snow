-- Endless Summer, water: rivers, lakes and the sea get a summer colour. Only how they look, not how deep or fast they are.
--
-- The colour of water is `baseColor` times a strip of colours, `depthGradientTex`: its left end is the shore, its right
-- end is where the look goes through `depthGradientMax` metres of water. Far away the look is flat, so that is
-- much more than the depth. A brown strip cannot be tinted blue, so the water gets a strip of ours.
-- The engine reads the numbers for every frame, but the pictures only in reloadTextures().

local util = require('ge/extensions/endlessSummer/util')
local field, objectsOf = util.field, util.objectsOf

local M = { count = 0 } -- how much water has the look

-- density: how fast the ground disappears, about 1 / metres
local LOOKS = {
  { name = 'lagoon', density = '0.8', underwater = '44 150 152 240' },
  { name = 'blue', density = '1.1', underwater = '24 74 124 240' },
  { name = 'green', density = '1.4', underwater = '30 92 66 240' },
}
local DEPTH = { River = '15', WaterBlock = '20', WaterPlane = '40' } -- metres to the darkest colour
local REFLECT = 0.35 -- at most: a river full of grey sky has no colour of its own

local saved = {} -- { id, field, value }

local function reload(obj) pcall(function() obj:reloadTextures() end) end

function M.apply(number)
  local look = LOOKS[number]
  for class, depth in pairs(DEPTH) do
    for _, obj in ipairs(objectsOf(class)) do
      -- a waterfall is a steep river made of foam, it stays white
      if not (field(obj, 'rippleTex') .. field(obj, 'foamTex')):lower():find('waterfall', 1, true) then
        local reflect = math.min(REFLECT, tonumber(field(obj, 'reflectivity')) or REFLECT)
        for name, value in pairs({ reflectivity = tostring(reflect), baseColor = '255 255 255 255', depthGradientMax = depth,
          waterFogDensityOffset = '0',
          depthGradientTex = '/art/endlessSummer/water/es_water_' .. look.name .. '_b.color.png',
          waterFogDensity = look.density, underwaterColor = look.underwater }) do
          local before = field(obj, name)
          if before ~= '' or name == 'depthGradientTex' then -- a number the game does not tell could not be put back
            saved[#saved + 1] = { id = obj:getId(), field = name, value = before }
            obj:setField(name, 0, value)
          end
        end
        reload(obj)
        M.count = M.count + 1
      end
    end
  end
end

function M.revert()
  local changed = {}
  for i = #saved, 1, -1 do
    local s = saved[i]
    local obj = scenetree.findObjectById(s.id)
    if obj then
      obj:setField(s.field, 0, s.value)
      changed[s.id] = obj
    end
  end
  for _, obj in pairs(changed) do reload(obj) end
  saved, M.count = {}, 0
end

return M
