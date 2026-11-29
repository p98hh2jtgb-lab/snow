local M = {}
local order = {'spring', 'summer', 'autumn', 'winter'}
local season, intensity, auto, elapsed = 'off', 1, false, 0
local loaded, pending, status = false, false, ''
local edits, jobs, cursor, fog, snow = {}, {}, 1, nil, nil
local profiles = {
  spring = {grass = {0.87, 1.22, 0.76}, canopy = {0.93, 1.19, 0.82}, fog = 0},
  summer = {grass = {1.4, 0.92, 0.51}, canopy = {1.09, 1, 0.78}, fog = 0},
  autumn = {grass = {1.55, 0.82, 0.43}, canopy = {2.15, 0.63, 0.38}, fog = 0.00025},
}
local foliage = {'foliage', 'leaf', 'leaves', 'canopy', 'bush', 'shrub', 'fern', 'grass', 'meadow'}
local function matches(text, words)
  for _, word in ipairs(words) do if text:find(word, 1, true) then return true end end
  return false
end
local function reload(obj)
  if obj.flush then obj:flush() end
  obj:reload()
end
local function restore()
  jobs, cursor = {}, 1
  for id, edit in pairs(edits) do
    pcall(function()
      local obj = scenetree.findObjectById(id)
      if obj and obj:getField(edit.field, 0) == edit.applied then
        obj:setField(edit.field, 0, edit.original)
        reload(obj)
      end
    end)
  end
  edits = {}
  if fog then
    pcall(function()
      if math.abs(core_environment.getFogDensity() - fog.applied) < 1e-7 then
        core_environment.setFogDensity(fog.original)
      end
    end)
    fog = nil
  end
end
local function controlSnow()
  local core = extensions.snowWeather_core
  if not core then return end
  if season == 'off' then
    if snow then core.setModEnabled(snow.modEnabled) end
    snow = nil
    return
  end
  if not snow then snow = {modEnabled = core.getState().modEnabled} end
  local enabled = season == 'winter'
  if snow.applied ~= enabled then
    core.setModEnabled(enabled)
    snow.applied = enabled
  end
end
local function emit()
  guihooks.trigger('SeasonsAnywhereState', {season = season, intensity = intensity, auto = auto, status = status})
end
local function apply()
  restore()
  status = ''
  if not loaded then status = 'Load a map to preview.'; emit(); return end
  local ok = pcall(controlSnow)
  if not ok then status = 'Winter integration failed; check the game log.'; emit(); return end
  if season == 'winter' then
    status = extensions.snowWeather_core and 'Use Snow Weather for Winter settings.' or 'Install original Snow Anywhere separately for Winter.'
  elseif profiles[season] then
    jobs = scenetree.findClassObjects('Material') or {}
    local env = core_environment
    if env and env.getFogDensity and env.setFogDensity and season == 'autumn' then
      pcall(function()
        local original = env.getFogDensity()
        if type(original) ~= 'number' then return end
        local value = math.max(original, profiles.autumn.fog * intensity)
        env.setFogDensity(value)
        fog = {original = original, applied = env.getFogDensity()}
      end)
    end
    status = 'Preview: supported foliage materials only.'
  end
  emit()
end
local function tint(name, profile)
  local obj = scenetree.findObject(name)
  if not obj then return end
  local version = tonumber(obj:getField('version', 0)) or 1
  local texture = obj:getField(version >= 1.5 and 'baseColorMap' or 'diffuseMap', 0) or ''
  local text = (name .. ' ' .. texture):lower()
  if not matches(text, foliage) or matches(text, {'bark', 'trunk', 'road', 'vehicle', 'grasscrete'}) then return end
  local id = obj:getId()
  if edits[id] then return end
  local field = version >= 1.5 and 'baseColorFactor' or 'diffuseColor'
  local original = obj:getField(field, 0)
  local r,g,b,a = (original or ''):match('^%s*(%S+)%s+(%S+)%s+(%S+)%s+(%S+)%s*$')
  r,g,b,a = tonumber(r),tonumber(g),tonumber(b),tonumber(a)
  if not (r and g and b and a) then return end
  local color = matches(text, {'grass', 'meadow'}) and profile.grass or profile.canopy
  if season == 'autumn' and color == profile.canopy then
    local hue = 0
    for i = 1, #name do hue = (hue * 31 + name:byte(i)) % 97 end
    if hue < 32 then color = {2.4, 0.42, 0.33}
    elseif hue > 64 then color = {1.9, 0.83, 0.33} end
  end
  local function scale(x, i) return x * (1 + intensity * (color[i] - 1)) end
  obj:setField(field, 0, string.format('%.6f %.6f %.6f %.6f', scale(r,1), scale(g,2), scale(b,3), a))
  edits[id] = {field = field, original = original, applied = obj:getField(field, 0)}
  reload(obj)
end
local function nextSeason()
  for i, value in ipairs(order) do
    if season == value then
      local nextValue = order[i % #order + 1]
      return nextValue == 'winter' and not extensions.snowWeather_core and 'spring' or nextValue
    end
  end
  return order[1]
end
function M.select(value)
  if not profiles[value] and value ~= 'winter' and value ~= 'off' then return end
  season, elapsed, pending = value, 0, true
  if value == 'off' then auto = false end
  emit()
end
function M.next() M.select(nextSeason()) end
function M.setAuto(value)
  auto, elapsed = value == true, 0
  if auto and season == 'off' then M.next() else emit() end
end
function M.setIntensity(value)
  if type(value) ~= 'number' or value ~= value then return end
  intensity, pending = math.max(0, math.min(1, value)), true
end
function M.onUpdate(_, dtSim)
  if not loaded then return end
  if auto then
    elapsed = elapsed + (dtSim or 0)
    if elapsed >= 12 then M.next() end
  end
  if pending then pending = false; apply() end
  local profile = profiles[season]
  if profile and intensity > 0 then
    for _ = 1, 12 do
      local name = jobs[cursor]
      if not name then break end
      cursor = cursor + 1
      pcall(tint, name, profile)
    end
  end
end
function M.onExtensionLoaded() local mission = getMissionFilename(); loaded = mission ~= nil and mission ~= ''; pending = true end
function M.onClientPostStartMission() loaded, pending = true, true end
function M.onClientEndMission() restore(); loaded, pending, elapsed = false, false, 0 end
function M.onExtensionUnloaded()
  restore()
  season = 'off'
  pcall(controlSnow)
end
function M.onEditorActivated() restore(); loaded = false end
function M.onEditorDeactivated() local mission = getMissionFilename(); loaded, pending = mission ~= nil and mission ~= '', true end
M.requestState = emit
return M
