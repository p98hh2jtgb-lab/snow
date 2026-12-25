-- Endless Roads: the straight road in the sky, over lava. Its first part is flat, then ten challenges one after the other, each
-- `course.PART` metres long, and at the end the car comes down to the ground by the flag of the finish.
--
-- This file only plans the way: where it goes up and down, what each challenge is. jump.lua builds it and the cannons come later.

local course = require('ge/extensions/endlessRoads/course')

local M = {}

-- The challenges in order. Each is a kind of course.lua: waves, twist, humps, cannons, slant, ripples
M.CHALLENGES = { 'waves', 'twist', 'cannons', 'humps', 'slant', 'ripples', 'twist', 'waves', 'cannons', 'slant' }

-- What the levels change. speed: of the cannon balls, 1 is normal. gap: metres of flat road before the first challenge
M.LEVELS = {
  { name = 'Level 1', speed = 1.0, gap = 30 },
  { name = 'Level 2', speed = 1.2, gap = 30 },
  { name = 'Level 3', speed = 1.4, gap = 30 },
}

-- The plan of level `n`: first, plain, long, ends, finish, surface(d, q) as in course.shape. Distances are along the way, from its start.
function M.plan(n)
  local level = M.LEVELS[n] or M.LEVELS[1]
  local plain = course.plain(level.gap)
  local long = plain + #M.CHALLENGES * course.PART + 40 -- 40 m of flat road at the end, the finish
  local surface = course.shape(function() return 0 end, long, true, plain, M.CHALLENGES)
  return { name = level.name, speed = level.speed, first = 0, plain = plain, long = long, ends = true, finish = long - 20, surface = surface, challenges = #M.CHALLENGES }
end

return M
