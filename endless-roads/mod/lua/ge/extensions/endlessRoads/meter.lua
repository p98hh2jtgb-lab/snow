-- Endless Roads: finds out what costs frame rate, on the computer of the player.
--
-- The button on the page Info. One group of things after the other goes out of sight for a moment, the frame rate is measured without it,
-- and it comes back. In between it is measured with everything, so a slow drift does not count. Nothing is built or deleted.

local util = require('ge/extensions/endlessRoads/util')

local M = {
  busy = false,
  doing = nil,     -- the name of the group that is away now, for the panel
  results = nil,   -- { fps = with everything, list = { { label, fps = without it, ms = what it costs }, ... } }, the dearest first
  changed = false, -- something new for the panel
}

local SKIP, TIME = 0.5, 1.2 -- seconds left out after a change, and seconds of measuring

local groups, at, away, left, frames, spent, with = {}, 0, false, 0, 0, 0, nil

-- objects(): the things of a group. They go out of sight, what is solid stays solid
function M.things(label, objects)
  local gone
  return { label = label, hide = function()
    gone = {}
    for _, obj in ipairs(objects()) do
      if obj.hidden ~= true then
        obj.hidden = true
        gone[#gone + 1] = obj:getId()
      end
    end
    return #gone > 0
  end, show = function()
    for _, id in ipairs(gone or {}) do
      local obj = scenetree.findObjectById(id)
      if obj then obj.hidden = false end
    end
    gone = nil
  end }
end

local function rest(wait) left, frames, spent = wait or SKIP, 0, 0 end

local function show()
  if away then
    away = false
    pcall(groups[at].show)
  end
end

-- list: { { label, hide() returns whether there was something, show(), wait = seconds until it is really gone }, ... }
function M.start(list)
  M.stop()
  groups, at, with = list, 0, nil
  M.busy, M.doing, M.results, M.changed = true, nil, { list = {} }, true
  rest()
end

-- Everything is back in sight. What was found so far stays
function M.stop()
  show()
  if M.busy then M.busy, M.doing, M.changed = false, nil, true end
end

local function nextGroup()
  while at < #groups do
    at = at + 1
    local ok, some = pcall(groups[at].hide)
    away = true
    if ok and some then
      M.doing, M.changed = groups[at].label, true
      return rest(groups[at].wait)
    end
    show()
  end
  local first = groups[1].label -- all of it together stays on top
  table.sort(M.results.list, function(a, b) return a.ms + (a.label == first and 1e6 or 0) > b.ms + (b.label == first and 1e6 or 0) end)
  for _, r in ipairs(M.results.list) do
    log('I', 'endlessRoads', string.format('FPS test: %d FPS without "%s", %d with it, it costs %.1f ms', r.fps, r.label, r.all, r.ms))
  end
  M.stop()
end

-- Every frame. took: seconds of the last one
function M.update(took)
  if not M.busy then return end
  if left > 0 then
    left = left - took
    return
  end
  frames, spent = frames + 1, spent + took
  if spent < TIME or frames < 5 then return end
  local ms = spent / frames * 1000
  if away then
    groups[at].ms = ms
    local wait = groups[at].wait
    show()
    return rest(wait)
  end
  if with then -- before it and after it, with everything
    local g, all = groups[at], (with + ms) / 2
    M.results.list[#M.results.list + 1] = { label = g.label, fps = math.floor(1000 / g.ms + 0.5), all = math.floor(1000 / all + 0.5), ms = math.floor((all - g.ms) * 10 + 0.5) / 10 }
  else M.results.fps = math.floor(1000 / ms + 0.5) end
  with = ms
  nextGroup()
end

-- The meshes `names`, or all objects of the classes
function M.named(names)
  return function()
    local out = {}
    for _, name in ipairs(names()) do out[#out + 1] = scenetree.findObject(name) end
    return out
  end
end
function M.classes(...)
  local list = { ... }
  return function()
    local out = {}
    for _, class in ipairs(list) do for _, obj in ipairs(util.objectsOf(class)) do out[#out + 1] = obj end end
    return out
  end
end

return M
