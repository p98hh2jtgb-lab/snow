-- Three Roads: what the panel says, what is built, and when. One track on the place the player chose, with three
-- levels: Easy, Normal and Hard. Each level is its own track — the same kind of road, but a bigger gap, a longer
-- run-up and something else that follows the car. Nothing here moves: track.lua builds it, forest.lua takes the
-- trees out of the way, and this file only decides what should stand.

local util = require('ge/extensions/threeRoads/util')
local forest = require('ge/extensions/threeRoads/forest')
local track = require('ge/extensions/threeRoads/track')

local M = {}

local TAG = 'threeRoads'
local SETTINGS_FILE = 'settings/threeRoads.json'
local VERSION = '1.0.0' -- same as in ui/modules/apps/ThreeRoads/app.json
local START_DELAY = 3    -- seconds after a level start before the map is changed

local DEFAULTS = {
  enabled = true, -- whether anything is built at all
  level = 1,      -- 1 Easy, 2 Normal, 3 Hard: a number in util.LEVELS
}
local HIGHEST = { level = #util.LEVELS }
local LOWEST = { level = 1 }
local function clampLevel(key, value) return math.max(LOWEST[key] or 0, math.min(HIGHEST[key] or 1e9, math.floor(value))) end

local settings = {}
local active = nil       -- the key the track was applied with, or nil when none stands
local startTimer = nil
local lastError = nil
local hidden = false     -- the panel is off the screen

-- helpers ------------------------------------------------------------------------------

local function levelLoaded()
  return (getMissionFilename and getMissionFilename() or '') ~= ''
end

-- The place on this map the player chose: { x, y, z, nose x, nose y }, or nil
local function placeSpot()
  if not levelLoaded() then return nil end
  local at = settings.places and settings.places[getMissionFilename()]
  if type(at) ~= 'table' then return nil end
  for i = 1, 5 do if not tonumber(at[i]) then return nil end end
  return at
end

local function key()
  if not settings.enabled then return nil end
  local at = placeSpot()
  if not at then return nil end
  return string.format('%d %.2f %.2f %.2f %.4f %.4f', settings.level, at[1], at[2], at[3], at[4], at[5])
end

local function attempt(what, fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then
    lastError = what .. ': ' .. tostring(err)
    log('E', TAG, lastError)
  end
  return ok
end

local function sendState()
  local here = levelLoaded()
  local state = { version = VERSION, error = lastError, hidden = hidden, level = here,
    info = track.info, problem = track.problem, busy = track.busy, waiting = track.waiting,
    place = here and placeSpot() ~= nil, chaser = track.info and track.info.chaser or nil }
  for k in pairs(DEFAULTS) do state[k] = settings[k] end
  guihooks.trigger('ThreeRoadsState', state)
end

local function switchOff(leaving)
  if active then attempt('track off', track.stop, leaving) end
  active = nil
end

-- Brings the track to what the settings ask for. Only when the key changed is it touched.
local function sync()
  if not levelLoaded() then return end
  lastError = nil
  local want = key()
  if active == want then return end
  switchOff(false)
  if want then
    active = want
    attempt('track', track.start, placeSpot(), settings.level)
  end
  sendState()
end

local function loadSettings()
  local file = jsonReadFile(SETTINGS_FILE)
  if type(file) ~= 'table' then file = {} end
  settings.version = 1
  for k, default in pairs(DEFAULTS) do
    local value = file[k]
    if type(value) ~= type(default) then value = default end
    settings[k] = value
  end
  for k in pairs(HIGHEST) do settings[k] = clampLevel(k, settings[k]) end
  settings.places = type(file.places) == 'table' and file.places or {} -- map -> place of the car
end

-- control ------------------------------------------------------------------------------

function M.set(key, value)
  if DEFAULTS[key] == nil or type(value) ~= type(DEFAULTS[key]) then
    log('E', TAG, 'unknown setting or wrong type: ' .. tostring(key))
    return
  end
  if HIGHEST[key] then value = clampLevel(key, value) end
  settings[key] = value
  jsonWriteFile(SETTINGS_FILE, settings, true)
  startTimer = nil
  sync()
  sendState()
end

-- The button "Build here": the start is where the car stands, its nose shows the way
function M.buildHere()
  local car = levelLoaded() and be:getPlayerVehicle(0)
  if not car then
    track.problem = track.NONE
    return sendState()
  end
  local p, d = car:getPosition(), car:getDirectionVector()
  local l = math.sqrt(d.x * d.x + d.y * d.y)
  if track.busy or l < 0.1 then return end
  if track.isOn(p) then -- the car would fall
    track.problem = track.HERE
    return sendState()
  end
  settings.places = settings.places or {}
  settings.places[getMissionFilename()] = { p.x, p.y, p.z, d.x / l, d.y / l }
  jsonWriteFile(SETTINGS_FILE, settings, true)
  switchOff(false) -- also the same place gets another try
  settings.enabled = true
  sync()
  sendState()
end

-- The button "Car to the start"
function M.toStart() attempt('track', track.toStart) end

function M.toggle()
  M.set('enabled', not settings.enabled)
  ui_message('Three Roads: ' .. (settings.enabled and 'ON' or 'OFF'), 3, TAG)
end

-- Numpad 7: takes the panel off the screen, or brings it back. Not kept in the settings: after the next start of
-- the game it is there again. The game moves its camera with numpad 7 too, so our key has an action map of its own,
-- which has to be asked before the game's maps, else both would answer.
local listening, listenWait = false, 0
local function keyMap() return scenetree.findObject('ThreeRoadsActionMap') end
local function listen(dt)
  listenWait = listenWait - dt
  if listenWait > 0 then return end
  listenWait = 1
  local map = keyMap()
  if map then
    map:pushFirst()
    listening = true
  end
end
local function stopListening()
  local map = listening and keyMap()
  if map then map:pop() end
  listening = false
end

function M.panel()
  hidden = not hidden
  guihooks.trigger('ThreeRoadsPanel', { hidden = hidden })
end

-- From the car: what follows it has hit it
function M.struck(k, x, y, z) track.struck(k, x, y, z) end

M.requestState = sendState

-- For Endless Summer: this mod still has something to build. It waits, so that no palm grows into a track
function M.starting() return startTimer ~= nil or track.busy end

-- hooks -------------------------------------------------------------------------------

local function scheduleStart()
  if settings.enabled and not active then startTimer = START_DELAY end
end

local function revertAll(leaving)
  switchOff(leaving)
  if leaving then attempt('forest', forest.leave) end
  startTimer = nil
  sendState()
end

function M.onUpdate(dtReal, dtSim)
  if not listening then listen(dtReal) end
  if forest.busy then forest.update() end
  if track.busy then
    local err = track.update()
    if err then
      lastError = err
      log('E', TAG, lastError)
    end
  end
  if active then
    local paused = simTimeAuthority and simTimeAuthority.getPause()
    local ok, err = pcall(track.watch, dtReal, paused and 0 or dtSim or dtReal)
    if not ok then
      lastError = 'track: ' .. tostring(err)
      log('E', TAG, lastError)
    end
  end
  if track.changed then
    track.changed = false
    sendState()
  end
  if startTimer then
    startTimer = startTimer - dtReal
    if startTimer <= 0 then
      startTimer = nil
      sync()
      sendState()
    end
  end
end

function M.onExtensionLoaded()
  loadSettings()
  if levelLoaded() then scheduleStart() end
end

function M.onClientStartMission()
  scheduleStart()
end

function M.onVehicleResetted(id)
  local car = be:getPlayerVehicle(0)
  if car and car:getId() == id and active then attempt('track', track.onVehicleReset, car) end
end

function M.onClientEndMission()
  revertAll(true)
  track.onLevelEnd()
end

function M.onExtensionUnloaded()
  stopListening()
  revertAll(false)
  while forest.busy do forest.update() end
end

-- Lua reload (Ctrl+L): the originals would be lost with this module, so they go back first
function M.onSerialize()
  stopListening()
  revertAll(true)
  return {}
end

return M
