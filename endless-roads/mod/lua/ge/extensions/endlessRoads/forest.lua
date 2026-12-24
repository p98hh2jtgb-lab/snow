-- Endless Roads: takes the trees and all else that comes from a forest off a piece of ground, and puts it back.
--
-- Two may ask for it at once, the big jump and a land, so each has a name. With Endless Summer on, that one does the work: it knows
-- which trees of the map it has taken out itself, and its palms must not grow there either.

local util = require('ge/extensions/endlessRoads/util')

local M = { busy = false }

local SLICE = 0.004 -- seconds of work per frame
local BATCH = 1500  -- things taken out or put back per frame

local tests = {}    -- name -> test(x, y): nothing may stand there
local cut = {}      -- what the map had there: { forest = id, item, x, y }
local job, sliceEnd, changes = nil, 0, 0
local clock = os.clockhp or os.clock

local function summer() return extensions and extensions.isExtensionLoaded and extensions.isExtensionLoaded('endlessSummer') and extensions.endlessSummer.keepFree and extensions.endlessSummer end

local function free(x, y)
  for _, test in pairs(tests) do if test(x, y) then return true end end
  return false
end

local function pace()
  if job and (clock() > sliceEnd or changes >= BATCH) then
    changes = 0
    coroutine.yield()
  end
end

-- The world editor asks for this after it has changed a forest
local function redraw() pcall(function() worldEditorCppApi.rebuildForestManagerInstanceData() end) end

-- all: also what stands where it still has to be free, because the map goes away
local function giveBack(all)
  local any = false
  for i = #cut, 1, -1 do
    local c = cut[i]
    if all or not free(c.x, c.y) then
      cut[i] = cut[#cut]
      cut[#cut] = nil
      local forest = scenetree.findObjectById(c.forest)
      if forest then forest:getData():addItem(c.item) end
      any, changes = true, changes + 1
      if not all then pace() end
    end
  end
  return any
end

local function work()
  local any = giveBack()
  if next(tests) then
    for _, forest in ipairs(util.objectsOf('Forest')) do
      local id, data = forest:getId(), forest:getData()
      for _, item in ipairs(data:getItems()) do
        local p = item:getPosition()
        if free(p.x, p.y) then
          cut[#cut + 1] = { forest = id, item = item, x = p.x, y = p.y }
          data:removeItem(item)
          any, changes = true, changes + 1
        end
        pace()
      end
    end
  end
  if any then
    redraw()
    util.reload()
  end
end

local function begin()
  local other = summer()
  if other then
    if next(tests) then other.keepFree(free) else other.release() end
    return
  end
  job, M.busy = coroutine.create(work), true
end

function M.keepFree(name, test)
  tests[name] = test
  begin()
end

function M.release(name)
  if not tests[name] then return end
  tests[name] = nil
  begin()
end

-- Is Endless Summer at work? Then it can have the physics read anew at any time
function M.othersWork()
  local other = summer()
  return other and other.working and other.working() or false
end

-- Is something still to go?
function M.working()
  local other = summer()
  return M.busy or other and other.planting() or false
end

-- One frame of work. Returns an error, or nil
function M.update()
  if not job then return end
  sliceEnd = clock() + SLICE
  local ok, err = coroutine.resume(job)
  if ok and coroutine.status(job) ~= 'dead' then return end
  job, M.busy = nil, false
  return not ok and tostring(err) or nil
end

-- The level or the Lua state goes away: all of it goes back at once
function M.leave()
  local other = next(tests) and summer()
  job, M.busy, tests = nil, false, {}
  if other then other.release() end
  giveBack(true)
end

return M
