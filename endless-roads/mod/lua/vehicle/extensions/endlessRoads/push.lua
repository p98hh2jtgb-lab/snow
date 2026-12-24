-- Endless Roads, in the car: what moves on the way after the big jump, and hits it: hammers, fists and cannon balls.
--
-- To the physics of the game they are not there. So alive.lua tells the car where the ones near it are, as round things with a speed, and
-- the parts of the car inside one of them are pushed out of it. That dents and turns the car as a real one would.

local M = {}

local OLD = 0.2        -- seconds after which nothing is left of what was told
local HARDEST = 32     -- metres per second one part is pushed by at once, at most
local OUTWARDS = 7     -- how fast a part inside is pushed out, per metre and second
local QUIET = 0.6      -- seconds between two sounds

local things, age, quiet = {}, 0, 0
local nodes, size = {}, 3

-- list: { number, x, y, z, speed x, y, z, radius, kg }, 0 kg for what no car can stop
function M.near(list) things, age = list, 0 end

function M.sound(event, volume)
  if nodes[1] then pcall(sounds.playSoundOnceFollowNode, event, nodes[1], volume) end
end

local function push(t, base, dt)
  local cx, cy, cz, r = t[2] - base.x, t[3] - base.y, t[4] - base.z, t[8]
  if cx * cx + cy * cy + cz * cz > (r + size) ^ 2 then return end
  local jx, jy, jz, hit = 0, 0, 0, nil
  local kg = t[9]
  for _, cid in ipairs(nodes) do
    local p = obj:getNodePosition(cid)
    local dx, dy, dz = p.x - cx, p.y - cy, p.z - cz
    local d = dx * dx + dy * dy + dz * dz
    if d < r * r then
      d = math.sqrt(d)
      if d < 0.01 then dx, dy, dz, d = 0, 0, 1, 1 end
      local nx, ny, nz = dx / d, dy / d, dz / d
      local v = obj:getNodeVelocityVector(cid)
      local fast = (t[5] - v.x) * nx + (t[6] - v.y) * ny + (t[7] - v.z) * nz + OUTWARDS * (r - d)
      if fast > 0 then
        local j = obj:getNodeMass(cid) * math.min(fast, HARDEST) -- what brings the part to the speed of the thing
        if kg > 0 then -- a ball cannot give more than it has
          local left = kg * math.max(0, t[5] * nx + t[6] * ny + t[7] * nz)
          j = math.min(j, left * 0.2)
          t[5], t[6], t[7] = t[5] - j * nx / kg, t[6] - j * ny / kg, t[7] - j * nz / kg
        end
        obj:applyForceVectorTime(cid, vec3(nx * j / dt, ny * j / dt, nz * j / dt), dt)
        jx, jy, jz, hit = jx + j * nx, jy + j * ny, jz + j * nz, cid
      end
    end
  end
  if not hit then return end
  if kg > 0 then obj:queueGameEngineLua(string.format('extensions.endlessRoads.struck(%d, %.1f, %.1f, %.1f)', t[1], jx, jy, jz)) end
  if quiet <= 0 then
    quiet = QUIET
    pcall(sounds.playSoundOnceFollowNode, 'event:>Destruction>Vehicle>vehicle_part_impact', hit, 1)
  end
end

function M.updateGFX(dt)
  quiet = quiet - dt
  if #things == 0 or dt <= 0 then return end
  age = age + dt
  if age > OLD then
    things = {}
    return
  end
  local base = obj:getPosition()
  for _, t in ipairs(things) do
    push(t, base, dt)
    t[2], t[3], t[4] = t[2] + t[5] * dt, t[3] + t[6] * dt, t[4] + t[7] * dt
  end
end

function M.onReset() things = {} end

function M.onExtensionLoaded()
  nodes = {}
  for _, node in pairs(v.data.nodes or {}) do nodes[#nodes + 1] = node.cid end
  size = 1 + math.max(obj:getInitialLength(), obj:getInitialWidth(), obj:getInitialHeight()) * 0.7
end

return M
