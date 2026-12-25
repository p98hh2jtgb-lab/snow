"""Runs the mod's Lua against a small fake of the engine: python3 tests/test_mod.py (needs lupa, pillow)."""
import gc, json, math, random, re, unittest
from pathlib import Path
from lupa.luajit21 import LuaRuntime
from PIL import Image

MOD = Path(__file__).resolve().parent.parent / 'mod'
GROUND = 'road', 'line', 'dirt', 'rock'  # what the car comes down on after the jump
Image.MAX_IMAGE_PIXELS = None

ENGINE = r'''
objects, byName, nextId, calls = {}, {}, 0, { rebuild = 0, materialReload = 0, collision = 0, newMaterial = 0, set = 0, search = 0 }
files, events, now = {}, {}, 0
os.clock = function() now = now + 1e-6 return now end
function frameTime() return 0.02 end
local O = {}
O.__index = O
function O:getField(k, i) return self.f[((i or 0) > 0 or self.class == 'GroundCover') and k .. '#' .. (i or 0) or k] or '' end
function O:setField(k, i, v)
  assert(type(v) == 'string', k .. ' must be set as a string')
  if self.name and k == 'material' then calls.newMaterial = calls.newMaterial + 1 end -- the engine builds it anew, slow
  if self.name then calls.set = calls.set + 1 end
  if self.class == 'GroundCover' or i > 0 then self.f[k .. '#' .. i] = v else self.f[k] = v end
end
function O:getId() return self.id end
function O:getName() return self.name end
function O:getInternalName() return self.f.internalName end
function O:getMaterialCount() return #self.mats end
function O:getMaterial(i) return self.mats[i + 1] end
function O:registerObject(n)
  self.name = n
  byName[n] = self
  -- a new Forest reads the trees of the level again, so they stand twice
  if self.class == 'Forest' then for _, t in ipairs(levelFile) do self:createNewItem(t[1], { p = t[2] }, 1) end end
end
function O:delete()
  assert(not (self.items and next(self.items)), 'deleting a Forest with items hangs the game')
  objects[self.id] = nil if self.name then byName[self.name] = nil end
end
function O:flush() end
function O:reload() calls.materialReload = calls.materialReload + 1 end
function O:postApply() end
function O:setScale(v) self.size = v end
function O:updateInstanceRenderData() assert(self.useInstanceRenderData and self.instanceColor) end
function O:getNodeCount() return #self.nodes end
function O:getNodePosition(i) return self.nodes[i + 1] end
function O:getNodeWidth() return 40 end
function O:reloadTextures() assert(self.f.depthGradientTex) self.strip = self.f.depthGradientTex calls.water = (calls.water or 0) + 1 end
function O:addObject() end
function O:setHidden(v) self.f.hidden = v and '1' or '' end
function O:isHidden() return self.f.hidden == '1' end
function O:getPosition() return self.pos end
function O:getWorldBox() return self.box end
-- terrain: 1024 m square, the materials lie in 128 m stripes along x
local function stripe(p) return math.floor((p.x + 512) / 128) end
function O:getMaterialIdxWs(p) return stripe(p) end
function O:getHeight(p) if cliff then return cliff(p.x, p.y) end return p.x > 384 and (p.x - 384) * 3 or 10 end
function O:updateMaterial(i, name)
  local mat = self.mats[i + 1]
  assert(mat.f.internalName == name, 'wrong terrain material index')
  dirty = true
  told[name] = true
end
-- roads and forests
function O:getEdgeCount() return #self.edges end
-- The engine shows a road half a second after its last change, one with a material of ours is never changed again
function O:insertNodeNoRegen(p, width, at)
  assert(at == -1 and self.name and self.f.material == 'endlessSummer_track_road' and byName[self.f.material] and not self.since)
  assert(math.abs(tonumber(self.f.textureLength) - 4 * width) < 0.001)
  self.edges, self.half = self.edges or {}, width / 2
  self.edges[#self.edges + 1] = vec3(p.x, p.y, p.z)
end
function O:regenerate() assert(#self.edges >= 2 and not self.since) self.since = ticks roadsMade = roadsMade + 1 end
function O:getMiddleEdgePosition(i) return self.edges[i + 1] end
function O:getLeftEdgePosition(i) local e = self.edges[i + 1] return vec3(e.x + self.half, e.y, 0) end
function O:getData() return self end
function O:getItems()
  local out = {}
  for _, i in pairs(self.items) do out[#out + 1] = i end
  table.sort(out, function(a, b) if a.pos.x ~= b.pos.x then return a.pos.x < b.pos.x end return a.pos.y < b.pos.y end) -- always the same order
  return out
end
function O:createNewItem(data, m, scale)
  assert(data.class == 'TSForestItemData' and data.f.shapeFile:find('%.c?dae$'))
  if data.f.shapeFile:find('^/temp') then coastShape(data) end
  local item = { data = data, pos = vec3(m.p.x, m.p.y, m.p.z), scale = scale,
    getPosition = function(i) return i.pos end,
    getObjBox = function(i) return { minExtents = vec3(0, 0, 0), maxExtents = vec3(1, 1, i.data.high or 6) } end,
    getData = function(i) return { getShapeFile = function() return i.data.f.shapeFile end,
      getName = function() return i.data.name end, getField = function(_, k) return i.data.f[k] or '' end } end }
  self:addItem(item)
  return item
end
function O:addItem(item) assert(not self.items[item]) self.items[item] = item end
function O:removeItem(item)
  assert(self.items[item], 'item is not in this forest')
  if not stubborn and not item.stuck then self.items[item] = nil end
end

local V = {}
V.__index = V
function V:set(x, y, z) self.x, self.y, self.z = x, y, z end
function V:dot(o) return self.x * o.x + self.y * o.y + self.z * o.z end
function V:length() return math.sqrt(self:dot(self)) end
function vec3(x, y, z) return setmetatable({ x = x, y = y, z = z }, V) end
function MatrixF() return { setFromEuler = function() end, setPosition = function(m, p) m.p = p end } end
function castRayStatic(from, dir, dist) -- one building at x 0..20, y 0..20
  if dir.z > 0 then return tunnel and 6 or dist end
  if cliff then return math.min(dist, math.max(0, from.z - math.max(cliff(from.x, from.y), rock and rock(from.x, from.y) or -1e4))) end
  if span then -- a bridge stands on this map
    local top, ground = spanTop(from.x, from.y), O.getHeight(nil, from)
    return math.min(dist, top and top <= from.z and from.z - top or dist, ground <= from.z and from.z - ground or dist)
  end
  local roof = from.x >= 0 and from.x < 20 and from.y >= 0 and from.y < 20 and 8 or 0
  return dist - roof
end
-- A bridge: long, half = half the width of the deck, wall = height, thick, foot = a slope before the wall, kerb = width and
-- rise of a walkway, bend = radius, gap / step = where the deck has a gap of 20 cm or a step of 6 cm, post = height of posts on the wall,
-- z = height of the deck, open = metres without walls at both ends. It starts at x, y and runs along `way`.
function spanAt(x, y)
  local dx, dy = x - span.x, y - span.y
  local s, q = dx * math.cos(span.way) + dy * math.sin(span.way), -dx * math.sin(span.way) + dy * math.cos(span.way)
  if span.bend then -- to the left
    local r = span.bend
    s, q = r * math.atan2(s, r - q), r - math.sqrt(s * s + (r - q) ^ 2)
  end
  return s, q
end
function spanPoint(s, q)
  if span.bend then local r = span.bend s, q = (r - q) * math.sin(s / r), r - (r - q) * math.cos(s / r) end
  return span.x + s * math.cos(span.way) - q * math.sin(span.way), span.y + s * math.sin(span.way) + q * math.cos(span.way)
end
function spanTop(x, y, bare)
  local s, q = spanAt(x, y)
  local side = math.abs(q)
  if s < 0 or s > span.long or side > span.half + span.thick then return nil end
  if span.gap and s > span.gap and s < span.gap + 0.2 then return nil end
  local z = span.z(s) - 0.015 * side + (span.step and s > span.step and 0.06 or 0)
  if span.kerb and side > span.half - span.kerb[1] then z = z + span.kerb[2] end
  if bare then return z end
  if s >= span.open and s <= span.long - span.open then
    if side > span.half then return z + span.wall + (span.post and s % 6 < 0.15 and span.post or 0) end
    if span.foot and side > span.half - span.foot then return z + (side - span.half + span.foot) / span.foot * 0.35 end
  end
  return z
end
function castRay(a, b, terrain, picture) assert(picture and not terrain) local z = spanTop(a.x, a.y) return z and { pt = vec3(a.x, a.y, z + (span.picture or 0)) } end
function newSpan(f)
  span = { x = -400, y = -100, way = 0.3, long = 320, half = 5, wall = 0.9, thick = 0.3, open = 0, z = function(s) return 10.4 + 25 * math.sin(s / 320 * 2) end }
  for k, v in pairs(f or {}) do span[k] = v end
end
function carOnSpan(s, q)
  newCar(spanPoint(s, q))
  car.z = spanTop(car.x, car.y) + 0.4
end
function O:setPosition(p) self.at = p end
function O:setTransform(m) self.at = m.p end
function O:createMesh(levels)
  assert(self.class == 'ProceduralMesh' and self.name and #levels == 1)
  local corners = 0
  for _, part in ipairs(levels[1]) do
    assert(byName[part.material].class == 'Material' and #part.faces % 3 == 0 and #part.faces > 0)
    corners = corners + #part.faces
    for _, f in ipairs(part.faces) do assert(part.verts[f.v + 1] and part.uvs[f.u + 1] and part.normals[f.n + 1]) end
  end
  assert(corners > 0 and corners <= 3 * 8192, 'too large, the game hangs')
  self.parts = levels[1]
end
function ours(class, kind) local n = 0 for _, o in pairs(objects) do if o.class == class and (o.name or ''):find('^endlessRoads_' .. (kind or 'bridge')) then n = n + 1 end end return n end
-- Our highest face over a point that is one of these materials and shows from above
function overlay(x, y, ...)
  local best
  for _, o in pairs(objects) do
    for _, part in ipairs(o.parts or {}) do
      local wanted = false
      for _, m in ipairs({ ... }) do wanted = wanted or part.material == 'endlessRoads_bridge_' .. m or part.material == 'endlessRoads_jump_' .. m end
      for i = 1, wanted and #part.faces or 0, 3 do
        local f = part.faces
        if part.normals[f[i].n + 1].z > 0.3 then
          local a, b, c = part.verts[f[i].v + 1], part.verts[f[i + 1].v + 1], part.verts[f[i + 2].v + 1]
          local px, py = x - o.at.x, y - o.at.y
          local d = (b.y - c.y) * (a.x - c.x) + (c.x - b.x) * (a.y - c.y)
          if math.abs(d) > 1e-9 then
            local u, v = ((b.y - c.y) * (px - c.x) + (c.x - b.x) * (py - c.y)) / d, ((c.y - a.y) * (px - c.x) + (a.x - c.x) * (py - c.y)) / d
            if u >= -1e-6 and v >= -1e-6 and u + v <= 1 + 1e-6 then
              local z = u * a.z + v * b.z + (1 - u - v) * c.z + o.at.z
              if not best or z > best then best = z end
            end
          end
        end
      end
    end
  end
  return best
end
-- Faces whose corners do not run clockwise, seen from where their normal points. They would be holes.
function broken() -- corners that are not numbers
  local n = 0
  for _, o in pairs(objects) do for _, p in ipairs(o.parts or {}) do for _, v in ipairs(p.verts) do if v.x ~= v.x or v.y ~= v.y or v.z ~= v.z then n = n + 1 end end end end
  return n
end

function turned()
  local n = 0
  for _, o in pairs(objects) do
    for _, part in ipairs(o.parts or {}) do
      for i = 1, #part.faces, 3 do
        local f = part.faces
        local a, b, c, m = part.verts[f[i].v + 1], part.verts[f[i + 1].v + 1], part.verts[f[i + 2].v + 1], part.normals[f[i].n + 1]
        local ux, uy, uz, vx, vy, vz = b.x - a.x, b.y - a.y, b.z - a.z, c.x - a.x, c.y - a.y, c.z - a.z
        local nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
        local l = math.sqrt(nx * nx + ny * ny + nz * nz)
        if l > 1e-4 and nx * m.x + ny * m.y + nz * m.z > 0 then n = n + 1 end
      end
    end
  end
  return n
end
-- The tyres feel the ground of the last reload, and the player's car has four wheels of 0.35 m radius
be = { reloadCollision = function()
  calls.collision = calls.collision + 1
  grip, baked = {}, {} -- the physics keep every mesh where it is now, also one that is only to be seen
  for _, o in pairs(objects) do if o.class == 'ProceduralMesh' and o.at then baked[#baked + 1] = { x = o.at.x, z = o.at.z, turn = o.turn, soft = o.f.collisionType == 'None', parts = #(o.parts or {}) } end end
  for i, m in ipairs(byName.theTerrain.mats) do grip[m.f.internalName] = m.f.groundmodelName end
end, getPlayerVehicle = function() return car end,
queueAllObjectLua = function(_, text) toCars[#toCars + 1] = text end }
toCars = {}
function newCar(x, y)
  car = { x = x, y = y, z = 10, high = 0, turn = 0 }
  local nodes = { [0] = { -0.9, 1.3 }, { -0.7, 1.3 }, { 0.9, 1.3 }, { 0.7, 1.3 }, { -0.9, -1.3 }, { -0.7, -1.3 }, { 0.9, -1.3 }, { 0.7, -1.3 } }
  function car:getId() return 77777 end
  function car:getJBeamFilename() return 'pigeon' end
  function car:getPosition() return vec3(self.x, self.y, self.z + self.high) end
  function car:getDirectionVector() return vec3(-math.sin(self.turn), math.cos(self.turn), 0) end
  function car:getDirectionVectorUp() return vec3(0, 0, 1) end
  function car:getWheelCount() return 4 end
  function car:getWheelAxisNodes(i) return { i * 2, i * 2 + 1 } end
  function car:getNodePosition(n)
    local x, y, c, s = nodes[n][1], nodes[n][2], math.cos(self.turn), math.sin(self.turn)
    return vec3(x * c - y * s, x * s + y * c, 0.35)
  end
  function car:queueLuaCommand(text) -- runs in a Lua of its own
    local wheels = {}
    for i = 0, 3 do wheels[i] = { node1 = i * 2, node2 = i * 2 + 1, radius = 0.35 } end
    local env = { pairs = pairs, string = string, table = table, wheels = { wheels = wheels }, obj = {
      getId = function() return 77777 end,
      queueGameEngineLua = function(_, back) extensions = { endlessRoads = M } assert(loadstring(back))() end } }
    setfenv(assert(loadstring(text)), env)()
  end
end
function wheelAt(i)
  local a, b = car:getNodePosition(i * 2), car:getNodePosition(i * 2 + 1)
  return car.x + (a.x + b.x) / 2, car.y + (a.y + b.y) / 2
end
-- like a real car: the rear axle goes where the car points, steer = 1 / radius of the curve
function steer(speed, curve, n)
  for _ = 1, n do
    local rear = { car.x + 1.3 * math.sin(car.turn), car.y - 1.3 * math.cos(car.turn) }
    rear = { rear[1] - speed * math.sin(car.turn), rear[2] + speed * math.cos(car.turn) }
    car.turn = car.turn + speed * curve
    move = { rear[1] - 1.3 * math.sin(car.turn) - car.x, rear[2] + 1.3 * math.cos(car.turn) - car.y }
    frames(1)
  end
  move = nil
end
function drive(dx, dy, n) move = { dx, dy } frames(n) move = nil end
-- decals: squares that are cut to the ground, found by their number
decals, decalsMade, roadsMade, ticks = {}, 0, 0, 0
Engine = { Render = { DecalMgr = {
  addDecalTangent = function(pos, up, left, template, size, frame, flags, alpha)
    assert(template.class == 'DecalData' and template.name and template.f.size == '1' and byName[template.f.material].class == 'Material')
    assert(frame == -1 and flags == 1 and alpha == 1) -- 0: gone after some seconds, 2: saved with the map
    assert(math.abs(up:dot(left)) < 1e-6 and math.abs(up:length() - 1) < 1e-6 and math.abs(left:length() - 1) < 1e-6)
    local id = 0
    while decals[id] do id = id + 1 end
    decalsMade = decalsMade + 1
    decals[id] = { id = id, template = template, size = size, x = pos.x, y = pos.y, z = pos.z, up = up, 
      ux = left.y * up.z - left.z * up.y, uy = left.z * up.x - left.x * up.z }
    return decals[id]
  end,
  getDecalInstance = function(id) return decals[id] end,
  removeDecal = function(decal) assert(decals[decal.id] == decal) decals[decal.id] = nil end,
} } }
-- everything that is a track in this picture: { x, y = middle, ux, uy = the way, long, wide }
function tracks()
  local out = {}
  for _, d in pairs(decals) do out[#out + 1] = { x = d.x, y = d.y, z = d.z, up = d.up, ux = d.ux, uy = d.uy, long = d.size, wide = d.size } end
  for id = 1, nextId do
    local o = objects[id]
    if o and o.since and ticks - o.since >= 0.5 then
      for i = 2, #o.edges do
        local a, b = o.edges[i - 1], o.edges[i]
        local l = math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
        out[#out + 1] = { x = (a.x + b.x) / 2, y = (a.y + b.y) / 2, z = (a.z + b.z) / 2, ux = (b.x - a.x) / l, uy = (b.y - a.y) / l,
          long = l, wide = 2 * o.half, road = true }
      end
    end
  end
  return out
end
function live() local n = 0 for _ in pairs(decals) do n = n + 1 end return n end
function ourRoads() local n = 0 for _, o in pairs(objects) do if o.since then n = n + 1 end end return n end
-- how far a point is from the nearest track, 0 on one
function off(x, y, list)
  local best = math.huge
  for _, d in ipairs(list or tracks()) do
    local ax, ay = x - d.x, y - d.y
    local along, across = math.abs(ax * d.ux + ay * d.uy) - d.long / 2, math.abs(ax * d.uy - ay * d.ux) - d.wide / 2
    best = math.min(best, math.sqrt(math.max(along, 0) ^ 2 + math.max(across, 0) ^ 2))
  end
  return best
end
-- the way of the wheels, `path` is filled by frames(). The worst distance from a track, of its last n points
path = {}
function bare(n)
  local worst, list = 0, tracks()
  for i = math.max(1, #path - n), #path do worst = math.max(worst, off(path[i][1], path[i][2], list)) end
  return worst
end
function gap() -- how far the worst wheel is from its track
  local worst, list = 0, tracks()
  for i = 0, 3 do local x, y = wheelAt(i) worst = math.max(worst, off(x, y, list)) end
  return worst
end
Sim = { getDataBlockSet = function() return { addObject = function() end } end }
core_terrain = { getTerrain = function() return byName.theTerrain end }
core_camera = { getPosition = function() return vec3(0, 0, 0) end }
function getAllVehicles() return { { getPosition = function() return vec3(-400, 100, 10) end } } end
hasJungle = true
FS = { findFiles = function(_, dir) return hasJungle and { dir .. 'main.materials.json' } or {} end,
  fileExists = function(_, path) return files[path] ~= nil end, directoryCreate = function(_, path) folders[path] = true end }
folders = {}
io = { open = function(path, mode)
  assert(mode == 'rb' or mode == 'wb')
  if mode == 'rb' and not files[path] then return nil, 'no such file' end
  assert(mode == 'rb' or folders[path:match('.*/')], 'no such folder')
  return { read = function() return files[path] end, write = function(_, bytes) files[path] = bytes end, close = function() end }
end }
-- The first plant of a shape: its materials have to be there, else the far picture stays without leaves for good
baked = {}
function coastShape(data)
  local path = data.f.shapeFile
  if baked[data] then return end
  baked[data] = true
  for length, name in assert(files[path], path):gmatch('([\173-\191])([%w_]+)') do
    assert(#name == length:byte() - 160 and byName[name], name .. ' is not loaded')
  end
  now = now + (stall or 0)
end
function readFile(path) return hasJungle and path:find('jungle_rock_island') and jungleItems or nil end

function createObject(class, name, f)
  nextId = nextId + 1
  local o = setmetatable({ id = nextId, class = class, f = f or {} }, O)
  if class == 'Forest' then o.items = {} assert(not name) end
  objects[nextId] = o
  if name then o:registerObject(name) end
  return o
end
scenetree = {
  findObject = function(k) return byName[k] or objects[tonumber(k)] end,
  findObjectById = function(id) return objects[id] end,
  findClassObjects = function(class)
    calls.search = calls.search + 1
    local out = {}
    for id = 1, nextId do if objects[id] and objects[id].class == class then out[#out + 1] = tostring(id) end end
    return out
  end,
}
loadedFiles = {}
function loadJsonMaterialsFile(path)
  loadedFiles[#loadedFiles + 1] = path
  for name, def in pairs(files[path] or realFile(path) or {}) do
    if type(def) == 'table' then
      assert(not byName[name], name .. ' is loaded twice')
      local f = { version = '1.5', alphaTest = def.alphaTest and '1' or '0' }
      for k, v in pairs(def.Stages and def.Stages[1] or def) do f[k] = type(v) == 'table' and table.concat(v, ' ') or tostring(v) end
      createObject(def.class, name, f).loaded = true
    end
  end
  if path:find('jungle_rock_island/art/shapes/groundcover') then createObject('Material', 'plants_grasses_v2', { version = '1.5' }) end
end
function getMissionFilename() return mission or '' end
function log(level, tag, msg) events[#events + 1] = level .. ' ' .. msg end
function ui_message() end
VariableRegistry = { get = function(name, default) return name == '$fps::waitForGPU' and 61.4 or default end }
panels, jumps = {}, {}
guihooks = { trigger = function(name, data) if name == 'EndlessRoadsState' then lastState = data elseif name == 'EndlessRoadsJump' then jumps[#jumps + 1] = data elseif name == 'EndlessRoadsPanel' then panels[#panels + 1] = data.hidden else lastTracks = data end end }
function jsonReadFile(p) return files[p] end
local function deep(t) if type(t) ~= 'table' then return t end local c = {} for k, v in pairs(t) do c[k] = deep(v) end return c end
function jsonWriteFile(p, t) files[p] = deep(t) end
-- Things placed with the World Editor. A model is 40 m long, 10 m wide and lies along x
function put(x, y, z, model, f)
  local o = createObject(f and f.class or 'TSStatic', nil, { shapeName = '/levels/italy/art/shapes/' .. (model or 'bridge_a') .. '.dae' })
  o.pos, o.turn, o.size, o.parent = vec3(x, y, z), { x = 0, y = 0, z = 0.5, w = 0.866 }, vec3(1, 1.5, 1), f and f.parent
  o.box = { minExtents = vec3(x - 20, y - 5, z - 2), maxExtents = vec3(x + 20, y + 5, z + 1) }
  return o
end
function O:getClassName() return self.class end
function O:getRotation() return self.turn end
function O:getScale() return self.size end
function O:setName(n) self.name = n end
function O:setPosRot(x, y, z, a, b, c, d)
  assert(math.abs(a * a + b * b + c * c + d * d - 1) < 1e-3)
  if self.parts then self.at, self.turn, self.moved = vec3(x, y, z), { x = a, y = b, z = c, w = d }, (self.moved or 0) + 1 return end
  self.pos, self.turn = vec3(x, y, z), { x = a, y = b, z = c, w = d }
  self.box = { minExtents = vec3(x - 20, y - 5, z - 2), maxExtents = vec3(x + 20, y + 5, z + 1) }
end
function O:serialize() return jsonEncode({ class = self.class, name = self.title, persistentId = 'p' .. self.id, shapeName = self.f.shapeName, filename = self.f.filename,
  position = { self.pos.x, self.pos.y, self.pos.z }, turn = self.turn, size = { x = self.size.x, y = self.size.y, z = self.size.z } }) end
function quat(q) return q end
Sim.getUniqueName = function(name) return name .. '_1' end
Sim.deserializeObjectFromText = function(text)
  if deaf then return 0 end
  local t = jsonDecode(text)
  assert(not t.name and not t.persistentId)
  local o = put(t.position[1], t.position[2], t.position[3])
  o.class, o.f, o.turn, o.size = t.class, { shapeName = t.shapeName, filename = t.filename }, t.turn, vec3(t.size.x, t.size.y, t.size.z)
  return o.id
end
Prefab = { getPrefabByChild = function(o) return o.parent end }
function placedNow() local out = {} for id = 1, nextId do local o = objects[id] if o and o.box and (o.f.shapeName or o.f.filename) and o.turn then out[#out + 1] = o end end return out end
sky = { cloud = 0.6, fog = 0.0002, time = 0.1, cirrus = 0 }
core_environment = {
  getCloudCover = function() return sky.cloud, 'CloudLayer' end, -- newer versions return more than the value
  setCloudCover = function(v) sky.cloud = v end,
  getFogDensity = function() return sky.fog, 'LevelInfo' end,
  setFogDensity = function(v) sky.fog = v end,
  getTimeOfDay = function() return { time = sky.time } end, setTimeOfDay = function(t) sky.time = t.time end,
  getCloudCirrusDensity = function() return sky.cirrus end, setCloudCirrusDensity = function(v) sky.cirrus = v end,
}
function layer(name, gm)
  return createObject('TerrainMaterial', nil, { internalName = name, groundmodelName = gm,
    baseColorBaseTex = '/levels/x/' .. name .. '.png', baseColorBaseTexSize = '2048',
    normalBaseTex = '/levels/x/' .. name .. '_nm.png', heightMacroTex = name == 'snow_deep' and '/levels/x/snow_h.png' or '' })
end
function level(size, water)
  mission = '/levels/johnson_valley/main.level.json'
  createObject('TerrainMaterialTextureSet', 'set', { baseTexSize = size .. ' ' .. size, macroTexSize = '1024 1024', detailTexSize = '1024 1024' })
  createObject('SimGroup', 'MissionGroup')
  scenetree.MissionGroup = byName.MissionGroup
  local t = createObject('TerrainBlock', 'theTerrain', { materialTextureSet = 'set', squareSize = '0.5' })
  t.box = { minExtents = vec3(-512, -512, 0), maxExtents = vec3(512, 512, 400) }
  t.mats = { layer('desert_sand', 'SAND'), layer('rock_cliff', 'ROCK'), layer('asphalt', 'ASPHALT'),
    layer('dirt_road', 'DIRT'), layer('BeachSand', 'SAND'), layer('grass_dry', 'GRASS'), layer('snow_deep', 'SNOW'),
    layer('dirt_loose', 'DIRT_DUSTY') }
  -- decals on top: { material, fields }, the last three are no dirt or have their shape in the picture
  local both = { baseColorMap = '/levels/x/b.png', opacityMap = '/levels/x/o.png', baseColorFactor = '0.9 0.6 0.4 1', normalMapStrength = '1.5' }
  for name, f in pairs({ m_dirt_tiretracks = both, utah_asphalt_road_dirt_edge = both, m_line_white = both,
    dirt_old = { colorMap = '/levels/x/old.dds', diffuseColor = '0.9 0.9 0.9 1' }, m_sand_tiretracks = both, wet_sand = {} }) do
    local copy = {}
    for k, v in pairs(f) do copy[k] = v end
    createObject('Material', name, copy)
    for i = 1, 3 do
      local road = createObject('DecalRoad', name .. i .. '_road', { drivability = '-1', material = name })
      road.edges, road.half, road.box = { vec3(0, 0, 0), vec3(0, 9, 0) }, 2, { minExtents = vec3(0, 0, 0), maxExtents = vec3(2, 9, 0) }
    end
  end
  shown, told, dirty = {}, {}, false
  for _, m in ipairs(t.mats) do shown[m.f.internalName] = m.f.baseColorBaseTex end
  -- a dirt track along the whole of the stripe that is called dirt_loose, and one across the desert
  for i, line in ipairs({ { 448, -512, 448, 512, 30 }, { -450, -512, -450, 512, 4 } }) do
    local road = createObject('DecalRoad', 'track' .. i, { drivability = '1' })
    road.edges, road.half = { vec3(line[1], line[2], 0), vec3(line[3], line[4], 0) }, line[5]
    road.box = { minExtents = vec3(line[1] - line[5], line[2], 0), maxExtents = vec3(line[3] + line[5], line[4], 0) }
  end
  levelFile = {}
  for i, shape in ipairs({ 'trees/trees_conifer/tree_pine_a', 'trees/Juniper/dry_bush_01', 'rocks/utah_rock_1', 'objects/streetlight' }) do
    levelFile[i] = { createObject('TSForestItemData', shape, { shapeFile = '/levels/Utah/art/shapes/' .. shape .. '.dae' }), vec3(-500 + i * 10, 300, 12) }
  end
  createObject('Forest'):registerObject('theForest')
  if water then createObject('WaterPlane', 'sea').pos = vec3(0, 0, water) end
  -- Utah's river, and a waterfall
  for name, ripple in pairs({ theRiver = 'levels/Utah/art/water/ripple4.dds', theFall = 'core/art/water/waterfall_foam_n.dds' }) do
    local river = createObject('River', name, { baseColor = '248 208 169 255', depthGradientMax = '5', waterFogDensity = '2', waterFogDensityOffset = '0',
      depthGradientTex = '/levels/Utah/art/water/depthcolor_ramp.png', underwaterColor = '148 119 80 240', rippleTex = ripple, reflectivity = '0.5', flowMagnitudePhysics = '2.75',
      emissive = '0', specularColor = '1 1 1 1', specularPower = '1200', foamTex = 'core/art/water/foam.dds', overallFoamOpacity = '2', foamMaxDepth = '0.75',
      rippleSpeed = '-1.2', ['rippleSpeed#1'] = '0.07', ['rippleSpeed#2'] = '0.017', overallWaveMagnitude = '0.1' })
    river.strip, river.nodes = river.f.depthGradientTex, { vec3(-512, 400, 5), vec3(-300, 400, 5) } -- 40 m wide
  end
  createObject('Material', 'dry_bush', { version = '1.5', alphaTest = '1', baseColorFactor = '1 0.5 1 1', baseColorMap = '/levels/x/art/bush.png' })
  createObject('Material', 'palm_leaves', { alphaTest = '1', diffuseColor = '1 1 1 1', colorMap = 'x.dds' })
  createObject('Material', 'street_sign', { version = '1.5', alphaTest = '1', baseColorFactor = '1 1 1 1', baseColorMap = '/levels/tree_valley/art/sign.png' })
  createObject('Material', 'tree_bark', { version = '1.5', alphaTest = '0', baseColorFactor = '1 1 1 1' })
end
function snapshot()
  local out = {}
  for id = 1, nextId do
    local o = objects[id]
    -- materials and item types of ours may stay
    if o and not o.loaded and not (o.name or ''):find('^endless[RS]') and o.name ~= 'plants_grasses_v2' then
      local keys = {}
      for k in pairs(o.f) do keys[#keys + 1] = k end
      table.sort(keys)
      for _, k in ipairs(keys) do if o.f[k] ~= '' then out[#out + 1] = id .. ' ' .. k .. '=' .. o.f[k] end end
    end
  end
  for _, i in pairs(byName.theForest.items) do out[#out + 1] = i.data.name .. ' stands' end
  for name, tex in pairs(shown) do out[#out + 1] = name .. ' shows ' .. tex end
  for id in pairs(decals) do out[#out + 1] = 'decal ' .. id end
  table.sort(out)
  return table.concat(out, '\n') .. string.format('\n%.6f %.6f %.6f %.6f', sky.cloud, sky.fog, sky.time, sky.cirrus)
end
-- After any change the engine builds the textures of the whole terrain again, once per frame. That is the slow part.
function render()
  if not dirty then return end
  dirty, calls.rebuild = false, calls.rebuild + 1
  for _, mat in ipairs(byName.theTerrain.mats) do
    if told[mat.f.internalName] then shown[mat.f.internalName] = mat.f.baseColorBaseTex end
  end
  told = {}
end
function frames(n)
  for _ = 1, n do
    M.onUpdate(0.05)
    if move then car.x, car.y = car.x + move[1], car.y + move[2] end -- the picture shows the car here
    ticks = ticks + 0.05
    if move then for i = 0, 3 do path[#path + 1] = { wheelAt(i) } end end
    render()
    now = now + frameTime()
  end
end
function terrainField(name, key)
  for _, o in pairs(objects) do if o.f.internalName == name then return o.f[key] end end
end
function forestItems(ours)
  local out = {}
  forests = 0
  for _, o in pairs(objects) do
    if o.class == 'Forest' then
      forests = forests + 1
      for _, i in pairs(o.items) do if (i.data.name:find('^endlessRoads') ~= nil) == ours then out[#out + 1] = i end end
    end
  end
  return out
end
function jungleItemsPlanted() return forestItems(true) end
function coverLayers()
  local out = {}
  covers = 0
  for _, o in pairs(objects) do
    if o.class == 'GroundCover' then
      covers = covers + 1
      if o.f['material#0'] ~= 'endlessRoads_grass' then out[#out + 1] = o.f['layer#0'] end
    end
  end
  table.sort(out)
  return table.concat(out, ' ')
end
function errors()
  local out = {}
  for _, e in ipairs(events) do if e:sub(1, 1) == 'E' then out[#out + 1] = e end end
  return table.concat(out, '\n')
end
'''


# The Lua of a car: 400 parts between 0 and 1.5 m, `high` is where its middle is, `surface` how high the lava stands
CAR = r'''
surface, high, asked, blasts, bangs, broken, sound, warnings, burning = -9, 0.7, 0, 0, 0, 0, 0, 0, false
function nop() end
function vec3(x, y, z) return { x = x, y = y, z = z } end
function log(level) if level ~= 'I' then warnings = warnings + 1 end end
function failing() error('no fuel') end
v = { data = { nodes = {}, refNodes = { [0] = { ref = 0, back = 1 } } } }
for i = 0, 399 do v.data.nodes[i] = { cid = i, z = i / 399 * 1.5 } end
obj = {
  inWater = function(self, cid) assert(self == obj) asked = asked + 1 return v.data.nodes[cid].z < surface end,
  getPosition = function() return vec3(100, 200, high) end,
  getInitialLength = function() return 4.5 end, getInitialWidth = function() return 1.9 end, getInitialHeight = function() return 1.5 end,
  addParticleByNodesRelative = function(self, a, b, speed, kind, width, count) assert(self == obj and a ~= b and v.data.nodes[a] and v.data.nodes[b] and count) end,
  getEnvTemperature = function(self) assert(self == obj) return 293 end,
}
beamstate = {
  addPlanet = function(c, radius, mass, time) assert(radius == 5 and time == 0.2) blasts, center = blasts + 1, { z = c.z, mass = mass } end,
  breakAllBreakgroups = function() broken = broken + 1 end }
sounds = { playSoundOnceFollowNode = function(event, node, volume) assert(v.data.nodes[node]) sound = sound + 1 end }
controller = { getController = function(name) return name == 'playerController' and walking or nil end }
-- like the game's: under water the fire goes out
fire = { updateGFX = function() assert(obj:getEnvTemperature() == 293) burning = hot and not obj:inWater(0) or false end,
  explodeVehicle = function() bangs, hot = bangs + 1, true end }
function drive(n) for _ = 1, n do lava.updateGFX(0.02) fire.updateGFX(0.02) end end
'''


# Two definitions in the form of the game's items.level.json
JUNGLE_ITEMS = '\n'.join(json.dumps(d) for d in [
    {'class': 'Forest', 'name': 'theForest'},
    {'class': 'GroundCover', 'name': 'forest_plants', 'material': 'plants_grasses_v2', 'maxBillboardTiltAngle': 60, 'Types': [
        {'layer': 'Forest', 'billboardUVs': [0, 0.75, 0.25, 0.25], 'probability': 0.6, 'sizeMin': 0.4, 'sizeMax': 0.7, 'maxClumpCount': 3},
        {'layer': 'Forest', 'billboardUVs': [0, 0.5, 0.25, 0.25], 'probability': None, 'sizeMin': 0.3},
        {'billboardUVs': [0, 0, 1, 1]}, {}]},
    {'class': 'GroundCover', 'name': 'Forest_bushes2', 'material': 'plants_grasses_v2', 'Types': [
        {'layer': 'Forest', 'billboardUVs': [0.5, 0.5, 0.5, 0.5], 'sizeMin': 0.8, 'sizeMax': 1.4}] * 8},
])


# The trees of East Coast USA: the leaves of each kind, and its shapes with the names of their materials
COAST = '/levels/east_coast_usa/art/shapes/trees/'
LEAVES = {'aspen': ['Birch_Leaves_01', 'm_birch_leaves_distant'], 'beech': ['beech_leaves', 'beech_blocker', 'm_beech_leaves_distant'],
          'oak': ['oak_leaves_01', 'oak_leaves_02', 'oak_leaves_03', 'm_oak_leaves_distant']}
COAST_SHAPES = {'aspen': ['small_c', 'forest_b', 'bush_b'], 'beech': ['small_c', 'large_c', 'bush_b'], 'oak': ['sml_b', 'large_a', 'large_c', 'bush_c']}


def shape_bytes(names):
    return b'\x93\x00\xff' + b''.join(bytes([0xa0 + len(n)]) + n.encode() + b'\x00\x01' for n in ['trunk_and_bark', *names]) + b'\xfe' * 9


# What each of the eight bridges must be made of, its road first
ROADS = ('sea_road', 'race_road', 'royal_road', 'street', 'road', 'plank', 'night_road', 'slab')
WALLS = ('stone', 'white', 'red', 'wood', 'marble', 'plaster', 'brick', 'block', 'terra')
DESIGNS = {1: ('sea_road', 'sea', 'plaster', 'terra', 'bloom'), 2: ('race_road', 'race', 'rubber', 'board'), 3: ('royal_road', 'royal', 'marble', 'gold'),
           4: ('street', 'balus', 'stone', 'block', 'bloom'), 5: ('road', 'brick', 'stone', 'bloom'), 6: ('plank', 'wood', 'rope'),
           7: ('night_road', 'tech', 'neon', 'pink'), 8: ('slab', 'lattice', 'red', 'paper')}


class ModTest(unittest.TestCase):
    def start(self, size=1024, water=None, jungle=True):
        self.lua = LuaRuntime()
        self.lua.execute(ENGINE)
        g = self.lua.globals()
        g.realFile = lambda path: self.table(json.loads((MOD / path[1:]).read_text())) if path.startswith('/art/endlessRoads/') else None
        g.hasJungle, g.jungleItems = jungle, JUNGLE_ITEMS
        plain = lambda t: {k: plain(v) for k, v in t.items()} if hasattr(t, 'items') else t
        def encode(t):
            t = plain(t)
            t['position'] = [t['position'][k] for k in (1, 2, 3)]
            return json.dumps(t)
        g.jsonEncode = encode
        g.jsonDecode = lambda text: self.lua.table_from(json.loads(text), recursive=True)
        g.package.path = str(MOD / 'lua/?.lua')
        self.source = (MOD / 'lua/ge/extensions/endlessRoads.lua').read_text()
        self.lua.globals().level(size, water)
        self.load()
        self.g = self.lua.globals()
        return self.g

    def grow(self):
        """Lets the mod work until everything is on and measured, returns the palms and bushes."""
        self.g.frames(70)  # a start after loading a level waits 3 s
        for _ in range(9000):
            self.g.frames(1)
            if not self.g.lastState.busy:
                return list(self.g.jungleItemsPlanted().values())
        self.fail('the mod never gets finished')

    settle = grow

    def table(self, data):
        return self.lua.table_from(data, recursive=True)

    def steps(self):
        return [(x.label, x.off) for x in self.g.lastState.steps.values()]

    def load(self):
        self.lua.globals().M = self.lua.execute(self.source)
        self.lua.execute('M.onExtensionLoaded()')

    def set(self, key, value):
        self.g.M.set(key, value)

    lua = None  # a test of a car alone has no map

    def tearDown(self):
        errors = self.lua and self.lua.globals().errors() or ''
        self.lua = self.g = None
        gc.collect()  # each map is a Lua of its own, together they are too much for a small computer
        self.assertEqual(errors, '')

    def test_material_names(self):
        self.start()
        # gravel is a road only where roads are, everything mostly under roads is one, a railway and old asphalt are not
        for want, *a in ((False, 'gravel', 'GRAVEL'), (True, 'gravel', 'GRAVEL', 0.2), (True, 'dirt_gravel', 'GRAVEL'), (True, 'Dirt', 'GRAVEL'),
                         (True, 'trail', 'DIRT'), (True, 'dirt_road', ''), (False, 'railway_track', 'GRAVEL'), (False, 'old_road', 'ASPHALT_OLD'),
                         (False, 'dirt_loose', 'DIRT_LOOSE', 0.3), (True, 'dirt_loose', 'DIRT_LOOSE', 0.31), (False, 'dirt_grass', 'DIRT', 2), (False, 'rocky_dirt', 'DIRT_ROCKY'),
                         (False, 'Rock', 'ROCK', 0.9), (False, 'asphalt_dirt', 'DIRT', 0.9), (True, 'brown_01', 'DIRT', 0.5), (False, 'BeachSand', 'SAND', 0.9)):
            self.assertEqual(self.g.M.isRoad(a[0], a[1], True, *a[2:]), want, a)
        for name in ('dirt_tiretracks', 'Dirt_road_variation_03', 'm_mud_large', 'trail_01', 'dirt_road_gravels'):
            self.assertTrue(self.g.M.isDirt(name), name)
        for name in ('utah_asphalt_road_dirt_edge', 'm_line_white', 'm_mud_water', 'railway_gravel', 'endlessSummer_track_road', 'road_invisible', ''):
            self.assertFalse(self.g.M.isDirt(name), name)

    def test_dirt_roads(self):
        g = self.start()
        g.be.reloadCollision()
        grip, before = dict(g.grip), g.snapshot()
        m = lambda name, key: g.byName[name].f[key]
        self.set('enabled', True)
        self.settle()
        self.assertEqual(g.calls.rebuild, 0)  # nothing is chosen
        for n, (look, model) in enumerate((('asphalt', 'ASPHALT'), ('gravel', 'GRAVEL'), ('soil', None), ('mountain', 'ASPHALT_OLD'), ('concrete', 'ASPHALT'), ('cobbles', 'COBBLESTONE')), 1):
            self.set('roads', n)
            self.settle()
            self.assertEqual((g.lastState.counts.roads, g.lastState.counts.decals, set(g.lastState.grounds.split(', '))), (2, 3, {'dirt_road', 'dirt_loose'}))
            self.assertEqual(g.calls.rebuild, n)  # one for every change
            for name in ('dirt_road', 'dirt_loose'):
                self.assertIn(f'es_{look}_b_1024', g.shown[name])
                self.assertIn(f'es_{look}_nm_1024', g.terrainField(name, 'normalDetailTex'))
                self.assertEqual(g.grip[name], model or grip[name])
            self.assertEqual(len({g.terrainField(n, 'normalBaseTex') for n in ('dirt_road', 'dirt_loose')}), 1)  # one set of textures
            flat = look not in ('gravel', 'soil')
            self.assertEqual(g.terrainField('dirt_road', 'normalMacroStrength') == '0.1 0.1', flat)
            image = m('m_dirt_tiretracks', 'baseColorMap')
            self.assertEqual(image, f'/art/endlessRoads/roads/es_road_{look}_b.color.png')
            self.assertTrue((MOD / image.lstrip('/')).is_file())
            self.assertEqual((m('m_dirt_tiretracks', 'opacityMap'), m('m_dirt_tiretracks', 'baseColorFactor')), ('/levels/x/o.png', '1 1 1 1'))
            self.assertEqual(m('m_dirt_tiretracks', 'normalMapStrength'), '0.3' if flat else '1.5')
            self.assertEqual(m('dirt_old', 'colorMap'), '/levels/x/old.dds')
            self.assertNotEqual(m('dirt_old', 'diffuseColor'), '0.9 0.9 0.9 1')
            for name in ('utah_asphalt_road_dirt_edge', 'm_line_white'):
                self.assertEqual(m(name, 'baseColorMap'), '/levels/x/b.png')
            self.assertEqual(g.shown['desert_sand'], '/levels/x/desert_sand.png')  # nature is not touched
        self.set('roads', 0)
        self.settle()
        for name in ('dirt_road', 'dirt_loose'):
            self.assertEqual((g.shown[name], g.grip[name]), (f'/levels/x/{name}.png', grip[name]))
        self.assertEqual(g.snapshot(), before)
        self.set('roads', 2)
        g.frames(2)
        g.M.onClientEndMission()
        self.assertEqual((m('m_dirt_tiretracks', 'baseColorMap'), m('dirt_old', 'diffuseColor')), ('/levels/x/b.png', '0.9 0.9 0.9 1'))

    def test_quick_off_on_off_keeps_the_originals(self):
        g = self.start()
        before = g.snapshot()
        for on, frames in ((True, 14), (False, 3), (True, 200), (False, 1), (True, 420), (False, 2), (True, 520), (False, 0), (True, 3), (False, 0)):
            self.set('enabled', on)
            g.frames(frames)  # switched off again half way
        self.settle()
        self.assertEqual(g.snapshot(), before)

    def lava_car(self, walking=False, burns=True):
        """The Lua of one car with 400 parts, with the lava part loaded"""
        lua = LuaRuntime()
        lua.execute(CAR)
        g = lua.globals()
        g.walking = walking
        if not burns:
            g.fire.updateGFX = g.nop
        g.lava = lua.execute((MOD / 'lua/vehicle/extensions/endlessRoads/lava.lua').read_text())
        g.lava.onExtensionLoaded()
        return g

    def test_car_explodes_in_the_lava_of_the_jump_but_not_in_water(self):
        g = self.lava_car()
        g.lava.water = False
        g.surface = 1
        g.drive(200)
        self.assertEqual(g.blasts, 0)
        g.surface = -9
        g.lava.burn()
        g.lava.burn()
        g.drive(50)
        self.assertEqual((g.blasts, g.bangs, g.burning, g.warnings), (1, 1, True, 0))
        g.lava.onReset()
        g.lava.burn()
        self.assertEqual(g.blasts, 2)
        g = self.lava_car(walking=True)
        g.lava.burn()
        self.assertEqual(g.blasts, 0)

    def test_lua_reload_and_editor_save(self):
        g = self.start()
        before = g.snapshot()
        self.set('enabled', True)
        self.grow()
        saved = lambda: re.sub(r'(?m)^\w+ shows .*\n', '', g.snapshot())  # what is in the objects, not on the screen
        content = lambda: sorted(re.sub(r'(?m)^\d+ ', '', g.snapshot()).splitlines())
        summer = content()
        g.M.onEditorBeforeSaveLevel()
        self.assertNotIn('endlessRoads', saved())
        self.assertIn('trees/trees_conifer/tree_pine_a stands', saved())
        g.M.onEditorAfterSaveLevel()
        g.frames(40)
        self.grow()
        self.assertEqual(content(), summer)
        g.M.onSerialize()
        self.assertNotIn('endlessRoads', saved())
        self.load()
        g.frames(40)
        self.grow()
        self.set('enabled', False)
        self.settle()
        self.assertEqual(g.snapshot(), before)

    def bridge(self, at=100, **shape):
        self.start()
        self.lua.globals().shape = self.table(shape)
        self.lua.execute(f'newSpan(shape) carOnSpan({at}, 1)')

    def look(self):
        """Is the new road above the old one everywhere, and is it as wide?"""
        g = self.lua.globals()
        self.assertEqual(g.errors(), '')
        self.assertEqual(g.turned(), 0)
        self.assertGreater(g.ours('ProceduralMesh'), 0)
        info = self.state().bridgeInfo
        s = g.span
        self.assertAlmostEqual(info.length, s.long, delta=5) # a low end without walls could be any road
        inner = s.half - (s.foot or 0) - 0.2
        for i in range(60):
            a = 4.5 + (s.long - 5) * i / 60
            if s.gap and abs(a - s.gap - 0.1) < 0.3:
                continue
            for part in (-1, -0.6, -0.1, 0.4, 0.9):
                x, y = g.spanPoint(a, part * inner)
                old, new = g.spanTop(x, y), g.overlay(x, y, *ROADS) or g.overlay(x, y, 'stone', 'wood')
                if not new and s.wall == 0 and a < 8 and abs(part) == 1:
                    continue # beside the first wall
                self.assertIsNotNone(new, f'no road at {a:.0f} m, {part * inner:.1f} m from the middle')
                self.assertTrue(0 < new - old < 0.2, f'{new - old:.3f} above the old deck at {a:.0f} m, {part * inner:.1f} m')
            if s.wall > 0.3 and s.open < a < s.long - s.open:
                for way in (-1, 1): # the old wall is inside the new one
                    x, y = g.spanPoint(a, way * (s.half + s.thick * 0.5))
                    self.assertGreater(g.overlay(x, y, *WALLS), g.spanTop(x, y, True) + s.wall)
        return info

    def state(self):
        return self.lua.globals().lastState

    def test_a_bridge_gets_a_new_look_and_goes_back(self):
        self.bridge()
        g = self.lua.globals()
        before = g.snapshot()
        self.set('bridge', 1)
        self.assertEqual(g.ours('ProceduralMesh'), 0)     # the mod is off
        self.set('enabled', True)
        self.settle()
        info = self.look()
        self.assertGreater(info.lamps, 10)
        self.assertIn(('Bridge', False), self.steps())
        used = self.lua.eval('function() local out = {} for _, o in pairs(objects) do for _, p in ipairs(o.parts or {}) do out[p.material] = true end end return out end')
        kinds = set()
        for design, (road, *own) in DESIGNS.items():
            self.set('bridge', design)
            self.settle()
            info = self.look()
            self.assertGreater(info.lamps, 10)
            self.assertEqual(info.arches > 0, design in (1, 3, 4, 5))
            names = {n.replace('endlessRoads_bridge_', '') for n in used().keys()}
            for name in (road, *own):
                self.assertIn(name, names)
            for other, (its_road, *_) in DESIGNS.items():
                if other != design:
                    self.assertNotIn(its_road, names)
            kinds.add(frozenset(names))
        self.assertEqual(len(kinds), len(DESIGNS))
        collision = g.calls.collision
        self.set('bridge', 0)
        self.settle()
        self.assertEqual(g.ours('ProceduralMesh'), 0)
        self.assertEqual(g.calls.collision, collision + 1) # else its walls would stand there unseen
        self.set('bridge', 3)
        self.settle()
        self.look()
        self.set('enabled', False)
        self.settle()
        self.assertEqual(g.ours('ProceduralMesh') + g.ours('SpotLight'), 0)
        self.assertEqual(g.snapshot(), before)

    def test_all_kinds_of_bridges(self):
        hump = 'function(s) return 10.4 + 14 * math.sin(s / 320 * math.pi) end'
        for name, shape in {
            'a bend': dict(bend=260), 'walkways': dict(kerb='{ 1.4, 0.16 }', half=6.5), 'sloping walls': dict(foot=0.3, wall=0.8),
            'a gap and a step': dict(gap=150, step=60), 'no walls': dict(wall=0, thick=0), 'walls that start late': dict(open=12),
            'posts': dict(post=0.5), 'a narrow one': dict(half=2.2), 'a wide one': dict(half=11), 'down on both ends': dict(z=hump),
            'a lower picture': dict(picture=0.05), 'a short one': dict(long=40, z='function(s) return 14 + s * 0.1 end'),
            'a ramp': dict(z='function(s) return 10.4 + s * 0.12 end', long=200),
        }.items():
            for design, at in ((4, 0.6 * shape.get('long', 320)), *((n, 15) for n in DESIGNS)):
                with self.subTest(name, at=at, design=design):
                    self.start()
                    text = ', '.join(f'{k} = {v}' for k, v in shape.items())
                    self.lua.execute(f'newSpan({{ {text} }}) carOnSpan({at}, 1)')
                    self.set('bridge', design)
                    self.set('enabled', True)
                    self.settle()
                    info = self.look()
                    self.assertGreater(info.lamps, 0)

    def test_the_walls_are_as_high_as_the_stone_one(self):
        height = None
        for design in (4, 1, 2, 3, 5, 6, 7, 8):
            with self.subTest(design=design):
                self.bridge()
                self.set('bridge', design)
                self.set('enabled', True)
                self.settle()
                g = self.lua.globals()
                s, tops = g.span, []
                for i in range(40):  # between the posts, where nothing stands on the wall
                    x, y = g.spanPoint(104 + 0.05 + i * 0.1, s.half + s.thick * 0.5)
                    tops.append(g.overlay(x, y, *WALLS) - g.spanTop(x, y, True))
                height = height or min(tops)  # of the stone one, the first here
                self.assertAlmostEqual(min(tops), height, delta=0.03)

    def test_no_bridge_under_the_car(self):
        self.start()
        self.lua.execute('newSpan() newCar(-100, 300)')
        g = self.lua.globals()
        self.set('enabled', True)
        self.settle()
        self.set('bridge', 1)
        self.settle()
        self.assertIn('no bridge', self.state().bridgeProblem)
        self.assertEqual((self.state().bridge, g.ours('ProceduralMesh')), (0, 0))
        self.lua.execute('car = nil')
        self.set('bridge', 1)
        self.assertEqual(self.state().bridge, 0)
        self.lua.execute('carOnSpan(200, -2)')
        self.set('bridge', 1)
        self.settle()
        self.assertIsNone(self.state().bridgeProblem)
        self.look()
        # from anywhere else the colour changes, the bridge stays the same
        self.lua.execute('newCar(-100, 300)')
        self.set('bridge', 3)
        self.settle()
        self.look()
        # until the player stands on another one
        self.lua.execute('newSpan({ x = -350, y = 200, way = -0.4, long = 200 }) carOnSpan(50, 0)')
        self.set('bridge', 1)
        self.settle()
        self.look()

    def test_numpad_6_hides_the_panel(self):
        actions = json.loads((MOD / 'lua/ge/extensions/core/input/actions/endlessRoads.json').read_text())
        keys = json.loads((MOD / 'settings/inputmaps/keyboard_endlessRoads.json').read_text())
        self.assertEqual(keys, {'bindings': [{'control': 'numpad6', 'action': 'endlessRoads_panel'}]})
        press = actions['endlessRoads_panel']['onDown']
        self.start()
        g = self.lua.globals()
        g.M.requestState()
        self.assertFalse(self.state().hidden)
        self.lua.execute('extensions = extensions or {} extensions.endlessRoads = M')
        self.lua.execute(press)
        self.assertEqual(list(g.panels.values()), [True])
        g.M.requestState()
        self.assertTrue(self.state().hidden)  # a panel that is loaded again stays away
        self.lua.execute(press)
        self.assertEqual(list(g.panels.values()), [True, False])
        g.M.requestState()
        self.assertFalse(self.state().hidden)
        self.assertFalse(any('hidden' in dict(v.items()) for k, v in g.files.items() if k.startswith('settings/')))
        # the key is asked before the game's own, once
        self.lua.execute('''pushes, pops = 0, 0
            local map = createObject('ActionMap', 'EndlessRoadsActionMap')
            function map:pushFirst() pushes = pushes + 1 end
            function map:pop() pops = pops + 1 end''')
        g.frames(400)
        self.assertEqual((g.pushes, g.pops), (1, 0))
        g.M.onSerialize()
        self.assertEqual((g.pushes, g.pops), (1, 1))
        self.assertEqual(g.errors(), '')

    def test_the_bridge_is_remembered(self):
        self.bridge()
        self.set('enabled', True)
        self.set('bridge', 1)
        self.settle()
        self.look()
        g = self.lua.globals()
        g.M.onClientEndMission()
        self.assertEqual(g.ours('ProceduralMesh'), 0)
        self.lua.execute('newCar(-100, 300) M.onExtensionLoaded() M.onClientStartMission()')
        self.settle()
        self.look()
        self.lua.execute("mission = '/levels/other/main.level.json'")
        g.M.onClientEndMission()
        g.M.onClientStartMission()
        self.settle()
        self.assertEqual(g.ours('ProceduralMesh'), 0)     # the spot belongs to one map
        self.assertEqual(g.errors(), '')

    def test_clicks_while_the_bridge_is_built(self):
        self.bridge()
        g = self.lua.globals()
        self.set('enabled', True)
        self.settle()
        for color in (1, 2, 0, 3, 1, 2):
            self.set('bridge', color)
            g.frames(15)
            self.lua.execute('carOnSpan(180, 1)')
        self.settle()
        self.look()

    def test_towers_keep_off_the_roads(self):
        self.bridge()
        g = self.lua.globals()
        self.lua.execute('''
          local ax, ay = spanPoint(80, -60) local bx, by = spanPoint(80, 60)
          local road = createObject('DecalRoad', 'under_the_bridge', { drivability = '1' })
          road.edges, road.half, road.box = { vec3(ax, ay, 0), vec3(bx, by, 0) }, 4, { minExtents = vec3(0, 0, 0), maxExtents = vec3(1, 1, 0) }
          -- metres along the bridge of everything that stands on the ground
          function feet() local out = {} for _, o in pairs(objects) do for _, p in ipairs(o.parts or {}) do for _, v in ipairs(p.verts) do
            if v.z + o.at.z < 12 then local s, q = spanAt(v.x + o.at.x, v.y + o.at.y) if math.abs(q) > 5 and s > 10 then out[#out + 1] = s end end end end end return out end''')
        self.set('bridge', 1)
        self.set('enabled', True)
        self.settle()
        self.look()
        feet = list(g.feet().values())
        self.assertGreater(len(feet), 20)
        self.assertGreater(min(abs(s - 80) for s in feet), 4)

    def test_the_road_stays_free_for_cars(self):
        """No design puts anything in the way of a car, between the walls and up to 4.5 m high"""
        for design in DESIGNS:
            with self.subTest(design=design):
                self.bridge()
                self.set('bridge', design)
                self.set('enabled', True)
                self.settle()
                self.look()
                hits = self.lua.eval("""function()
                  local n = 0
                  for _, o in pairs(objects) do for _, p in ipairs(o.parts or {}) do for i = 1, #p.faces, 3 do
                    local x, y, z = 0, 0, 0
                    for k = 0, 2 do local v = p.verts[p.faces[i + k].v + 1] x, y, z = x + v.x / 3, y + v.y / 3, z + v.z / 3 end
                    x, y, z = x + o.at.x, y + o.at.y, z + o.at.z
                    local s, q = spanAt(x, y)
                    if s > 0.5 and s < span.long - 0.5 and math.abs(q) < span.half - 0.6 then
                      local up = z - spanTop(x, y, true)
                      if up > 0.2 and up < 4.5 then n = n + 1 end
                    end
                  end end end
                  return n
                end""")
                self.assertEqual(hits(), 0)

    def test_what_was_chosen_when_it_was_one_mod(self):
        g = self.start()
        self.lua.execute("""files['settings/endlessSummer.json'] = { version = 4, bridge = 2, enabled = true, roads = 1, grass = 3, jump = 2, jumpCount = 9, jumps = { here = { 1, 2, 3, 1, 0 } } }
          M.onExtensionLoaded() M.requestState()""")
        self.assertEqual([self.state_of(k) for k in ('bridge', 'roads', 'jump', 'jumpCount', 'enabled')], [3, 1, 2, 9, True])  # before 1.5: 2 was white
        self.set('bridge', 0)  # now it has a file of its own
        self.assertEqual(g.files['settings/endlessRoads.json'].jumps.here[1], 1)
        self.assertIsNone(g.files['settings/endlessRoads.json'].grass)
        self.lua.execute("files['settings/endlessSummer.json'].bridge = 7 M.onExtensionLoaded()")
        self.assertEqual(self.state_of('bridge'), 0)
        # summer was off, and the roads with it
        self.lua.execute("files['settings/endlessRoads.json'] = nil files['settings/endlessSummer.json'] = { version = 4, enabled = false, roads = 1, designs = 2, bridge = 2 } M.onExtensionLoaded()")
        self.assertEqual([self.state_of(k) for k in ('bridge', 'roads')], [2, 0])

    def state_of(self, key):
        self.lua.execute('M.requestState()')
        return self.state()[key]

    def test_lamps_shine_at_night(self):
        self.bridge()
        g = self.lua.globals()
        self.lua.execute('core_camera.getPosition = function() return car:getPosition() end')
        self.set('bridge', 1)
        self.set('enabled', True)
        self.settle()
        glass = g.byName.endlessRoads_bridge_glass
        self.assertEqual((g.ours('SpotLight'), glass.f.emissiveFactor or '0 0 0'), (0, '0 0 0'))
        self.lua.execute('sky.time = 0.5 frames(200)')
        self.assertTrue(4 < g.ours('SpotLight') <= 14)
        self.assertNotEqual(glass.f.emissiveFactor, '0 0 0')
        shining = self.lua.eval('''function() local out = {} for _, o in pairs(objects) do if o.class == 'SpotLight' and o.f.isEnabled == 'true' then
          local s, q = spanAt(o.at.x, o.at.y) out[#out + 1] = s assert(s < 2 or s > 318 or math.abs(q) < 8 and o.at.z > spanTop(o.at.x, o.at.y, true)) end end return out end''')
        near = list(shining().values())
        self.assertTrue(near and max(abs(s - 100) for s in near) < 170)
        self.lua.execute('carOnSpan(300, 0) frames(40)')  # they come along
        self.assertLess(max(abs(s - 300) for s in shining().values()), 170)
        self.assertGreater(min(shining().values()), 130)
        reloads = g.calls.materialReload
        self.lua.execute('frames(100)')
        self.assertEqual(g.calls.materialReload, reloads)
        self.lua.execute('sky.time = 0.1 frames(20)')
        self.assertEqual((g.ours('SpotLight'), glass.f.emissiveFactor), (0, '0 0 0'))
        self.assertEqual(g.errors(), '')

    def placed(self, extra=''):
        self.start()
        self.lua.execute("newSpan({ x = -300, y = 0, way = 0, long = 120, z = function() return 30 end }) files['/levels/italy/art/shapes/bridge_a.dae'] = 'x'")
        self.lua.execute('for i = 0, 2 do local o = put(-280 + 40 * i, 0, 29.5) o.title = i == 0 and "myBridge" or nil end put(100, 100, 12, "house") ' + extra)
        self.lua.execute('carOnSpan(20, 0)')
        self.g.frames(60)
        self.assertEqual(self.g.errors(), '')

    def clear_cache(self):
        """The map is as it was, only the settings are still there"""
        self.g.M.onClientEndMission()
        self.lua.execute('for _, o in ipairs(placedNow()) do objects[o.id] = nil end newCar(-100, 300) old, mission = mission, ""')
        self.lua.execute("package.loaded['ge/extensions/endlessRoads/placed'] = nil") # the game was closed
        self.load()
        self.lua.execute('mission = old')

    def places(self):
        return sorted((round(o.pos.x, 6), round(o.pos.y, 6), round(o.pos.z, 6), o.turn.z, (o.size or o.scale).y, o.f.shapeName or o.f.filename) for o in self.g.placedNow().values())

    def test_placed_bridges_come_back(self):
        self.placed('put(-200.123456, 0.25, 29.123456)')
        bridges = [p for p in self.places() if 'bridge' in p[-1]]
        self.assertEqual(len(bridges), 4)
        self.assertEqual((self.state().placed.count, self.state().placed.restored), (4, 0)) # with the summer off, and not the house
        self.clear_cache()
        self.g.M.onClientStartMission()
        self.assertEqual(self.places(), bridges)           # the same place, turn and size
        self.g.frames(5)
        self.assertEqual((self.state().placed.count, self.state().placed.restored), (4, 4))
        self.assertEqual(self.g.errors(), '')
        # they stand on the map now, so the next start makes no doubles
        self.g.M.onClientEndMission()
        self.g.M.onClientStartMission()
        self.assertEqual(self.places(), bridges)
        self.assertEqual(self.state_of('placed').restored, 0)
        # another map has none of them
        self.clear_cache()
        self.lua.execute("mission = '/levels/other/main.level.json'")
        self.g.M.onClientStartMission()
        self.assertEqual(self.places(), [])

    def test_a_placed_bridge_can_get_a_design_and_come_back_with_it(self):
        self.placed()
        self.set('bridge', 2)
        self.set('enabled', True)
        self.settle()
        self.look()
        self.clear_cache()
        self.g.M.onClientStartMission()
        self.settle()
        self.look()
        self.assertEqual(len(self.places()), 3)

    def test_placed_bridges_without_the_text_of_the_game(self):
        self.placed()
        before = [p for p in self.places() if 'bridge' in p[-1]]
        self.clear_cache()
        self.lua.execute('deaf = true')
        self.g.M.onClientStartMission()
        self.assertEqual([p[:4] for p in self.places()], [p[:4] for p in before])
        self.clear_cache()
        self.lua.execute("files['/levels/italy/art/shapes/bridge_a.dae'] = nil") # the mod with the model is gone
        self.g.M.onClientStartMission()
        self.assertEqual(self.places(), [])
        self.assertIn('bridge_a.dae', self.state_of('placed').problem)
        self.assertEqual(self.state_of('placed').count, 3)                       # it may come back

    def test_moved_and_deleted_bridges(self):
        self.placed()
        self.lua.execute('local p = placedNow() p[1]:setPosRot(-281, 1, 29, 0, 0, 0.6, 0.8) objects[p[2].id] = nil')
        self.g.M.onEditorBeforeSaveLevel()
        self.g.M.onEditorAfterSaveLevel()
        want = [p for p in self.places() if 'bridge' in p[-1]]
        self.assertEqual(len(want), 2)
        self.clear_cache()
        self.g.M.onClientStartMission()
        self.assertEqual(self.places(), want)
        self.g.M.forget()
        self.assertEqual(self.state().placed.count, 0)
        self.assertEqual(self.places(), want)
        self.clear_cache()
        self.g.M.onClientStartMission()
        self.assertEqual(self.places(), [])

    def test_a_placed_prefab_and_the_switch(self):
        self.placed("local p = put(-280, 60, 30, nil, { class = 'Prefab' }) p.f = { filename = '/levels/x/my.prefab.json' } files[p.f.filename] = 'x' for _, o in ipairs(placedNow()) do if o.f.shapeName and o.f.shapeName:find('bridge') then o.parent = p end end")
        self.assertEqual(self.state().placed.count, 1)
        self.lua.execute('for _, o in ipairs(placedNow()) do o.parent = nil end')
        self.clear_cache()
        self.set('keep', False)
        self.g.M.onClientStartMission()
        self.assertEqual(self.places(), [])
        self.clear_cache()
        self.set('keep', True)
        self.g.M.onClientStartMission()
        self.assertEqual([p[-1] for p in self.places()], ['/levels/x/my.prefab.json'])

    def test_level_end_and_next_level(self):
        g = self.start()
        self.set('roads', 1)
        self.set('enabled', True)
        self.settle()
        self.assertIn('es_asphalt', g.shown['dirt_road'])
        g.M.onClientEndMission()
        g.frames(1)
        self.assertEqual(g.terrainField('dirt_road', 'baseColorBaseTex'), '/levels/x/dirt_road.png')
        g.M.onClientStartMission('x')
        self.settle()
        self.assertIn('es_asphalt', g.shown['dirt_road'])

    def test_odd_texture_size_is_left_alone(self):
        g = self.start(size=16384)
        self.set('roads', 1)
        self.set('enabled', True)
        self.settle()
        self.assertEqual(g.shown['dirt_road'], '/levels/x/dirt_road.png')

    def test_no_level(self):
        g = self.start()
        g.mission = ''
        self.set('roads', 1)
        self.set('enabled', True)
        g.frames(20)
        self.assertEqual(g.calls.rebuild, 0)

    def test_textures_have_the_size_their_name_says(self):
        self.start()
        lua = self.source
        looks = re.findall(r"'(\w+)'", ''.join(re.search(rf'local {name} = (.*)', lua)[1] for name in ('ROAD_LOOKS', 'LANDS')))
        self.assertEqual(len(looks), 11)
        for kind in looks:
            for size in re.findall(r'\[(\d+)\]', re.search(r'BASE_SIZES = (.*)', lua)[1]):
                self.check(f'es_{kind}_b_{size}.color.png', size)
        for size in re.findall(r'\[(\d+)\]', re.search(r'FINE_SIZES = (.*)', lua)[1]):
            for name in ('macro_b_{}.color', *(f'{kind}_{end}' for kind in looks for end in ('d_{}.color', 'nm_{}.normal'))):
                self.check(f'es_{name.format(size)}.png', size)

    def check(self, name, size):
        with Image.open(MOD / 'art/endlessRoads/terrain' / name) as img:
            self.assertEqual((img.size, img.mode), ((int(size),) * 2, 'RGB'), name)

    CLIFF = """function(x, y)
      local e = 100 + 6 * math.sin(y * 0.07) + 2 * math.sin(y * 0.31)
      if x < e then return 60 + 1.6 * math.sin(x * 0.05) + 0.35 * math.sin(x * 0.6 + y * 0.4) end
      local d = x - e
      if d < 12 then return 60 - 45 * (d / 12) ^ 0.7 end
      return 15 - math.min(10, (d - 12) * 0.05) + 1.2 * math.sin(x * 0.04) * math.cos(y * 0.05)
    end"""

    FLAT = 'function(x, y) return 20 + 0.3 * math.sin(x * 0.03) end'

    def cliff(self, ground=CLIFF, at=(-120, 0), turn=-math.pi / 2, build=True, water=None, **settings):
        """The car stands at `at` and looks along x. build: the button is pressed"""
        g = self.start(water=water)
        self.lua.execute(f"""cliff = {ground}
          newCar({at[0]}, {at[1]}) car.z = cliff(car.x, car.y) car.turn = {turn}
          car.speed = vec3(0, 0, 0) car.told = {{}}
          function car:getVelocity() return self.speed end
          function car:queueLuaCommand(text) 
            if text:find('lava') then self.told[#self.told + 1] = text elseif text:find('damage') then self.asked = (self.asked or 0) + 1 end
          end
          quatFromDir = function(d) return d end
          spawn = {{ safeTeleport = function(c, p, way) teleported = {{ p.x, p.y, p.z, way.x, way.y }} hops = (hops or 0) + 1 c.x, c.y, c.z = p.x, p.y, p.z end }}
          pace, wished = 1, {{}}
          simTimeAuthority = {{ get = function() return paused and 0 or pace end, getPause = function() return paused or false end,
            set = function(v) pace = v wished[#wished + 1] = v end, setInstant = function(v) pace = v wished[#wished + 1] = v end }}
          function barrier() -- 0 closed, 1 open
            local open, n = 0, 0
            for _, o in pairs(objects) do if o.class == 'ProceduralMesh' and o.at and math.abs(o.at.x + 114.6) < 0.2 and o.f.collisionType == 'None' and #o.parts >= 3 then
              n = n + 1
              open = open + (o.turn and 2 * math.asin(math.min(1, math.abs(o.turn.x or 0))) / 1.5 or 0)
            end end
            assert(n == 2, 'arms: ' .. n)
            return open / 2
          end
          function solidBarrier() -- arms the physics have kept across the road
            local n = 0
            for _, o in ipairs(baked or {{}}) do if o.soft and o.parts >= 3 and math.abs(o.x + 114.6) < 0.2 and o.z > -100 and math.abs(o.turn and o.turn.x or 0) < 0.6 then n = n + 1 end end
            return n
          end
          local ray = castRayStatic
          castRayStatic = function(from, dir, dist)
            local d = ray(from, dir, dist)
            if solidBarrier() > 0 and math.abs(from.x + 114.92) < 0.15 and math.abs(from.y) < 6 and from.z < cliff(from.x, from.y) + 4 then return math.min(d, 1.1) end
            return d
          end
          function hiddenArms() local n = 0 for _, o in pairs(objects) do if o.class == 'ProceduralMesh' and o.at and math.abs(o.at.x + 114.6) < 0.2 and o.at.z < -100 then n = n + 1 end end return n end
          function broken() -- a corner that is no number would take the whole mesh with it
            for _, o in pairs(objects) do for _, p in ipairs(o.parts or {{}}) do
              for _, list in ipairs({{ p.verts, p.normals, p.uvs }}) do for _, c in ipairs(list) do for _, v in pairs(c) do
                if v ~= v or math.abs(v) > 1e5 then return p.material end
              end end end
            end end
          end""")
        for key, value in settings.items():
            self.set(key, value)
        self.set('enabled', True)
        self.settle()
        if build:
            g.M.jumpHere()
            self.settle()
            self.assertIsNone(g.broken())
        return g

    def flight(self, g, speed):
        """The middle of a car that leaves the ramp: (metres from its end, height) until it meets the landing or falls"""
        info, end = g.M_jump(), []
        t, top, tan = 0, info.top, 0.17
        cos = 1 / math.sqrt(1 + tan * tan)
        while t < 12:
            t += 0.01
            x, z = speed * cos * t, top + 0.6 + speed * cos * tan * t - 9.81 * t * t / 2
            end.append((x, z))
            road = x > info.gap and g.overlay(info.lip + x, 0, *GROUND)
            if road and z < road + 0.6:
                return end
        return None

    def know(self, g):
        self.lua.execute("""function M_jump()
          local info = lastState.jumpInfo
          local at = files['settings/endlessRoads.json'].jumps[getMissionFilename()]
          local lip, top, land
          for x = at[1] + info.run - 2, at[1] + info.run + 2, 0.05 do
            local z = overlay(x, 0, 'strip', 'deck')
            if z then lip, top = x, z end
          end
          for x = lip + info.gap - 2, lip + info.gap + 2, 0.05 do
            if not land and overlay(x, 0, 'road', 'line') then land = x end
          end
          return { lip = lip, top = top, gap = land - lip, first = at[1] - 8, land = land, last = land + info.long - 0.1, info = info }
        end""")
        return g.M_jump()

    def test_a_jump_is_built_at_the_cliff(self):
        g = self.cliff(jump=1, jumpCount=6)
        info = self.state().jumpInfo
        self.assertEqual((self.state().jump, self.state().jumpProblem, info.cliff), (1, None, True))
        now = self.know(g)
        self.assertAlmostEqual(now.gap, info.gap, delta=1)
        self.assertLess(abs(now.lip - 98), 6)              # the ramp ends at the edge
        self.assertAlmostEqual(info.run, now.lip + 120, delta=1)
        self.assertGreater(now.top, 63)
        # the car is on the start line, right where it stood, with its nose to the jump
        x, y, z, tx, ty = g.teleported.values()
        self.assertEqual((x, y), (-120, 0))
        self.assertAlmostEqual(tx, 1, places=3)
        self.assertAlmostEqual(z, g.overlay(x, y, 'strip') + 0.4, delta=0.05)
        self.assertLess(z, 62.5)
        # the road is above the ground everywhere, also at its sides, and has no step a car would feel
        before = None
        x = now.first + 1
        while x < now.lip:
            road = g.overlay(x, 0, 'strip')
            for y in (-4.9, -2, 0, 2, 4.9):
                self.assertGreater(road, self.lua.eval(f'cliff({x}, {y})') - 0.05, x)
            if before:
                self.assertLess(abs(road - before), 0.2, x)
            before = road
            x += 0.5
        # at the speed on the sign the car clears the trains and comes down on the landing, not too hard
        roof = max(g.overlay(now.lip + x / 2, 0, 'iron', 'rubber') or 0 for x in range(10, int(info.gap * 2) - 10))
        self.assertLess(roof, now.top - 1.5)
        for faster in (1, 1.15, 1.4):
            way = self.flight(g, info.speed / 3.6 / 1.07 * faster)
            self.assertIsNotNone(way, faster)
            for x, z in way:
                if x < info.gap - 5:
                    self.assertGreater(z, roof + 1.5)
        self.assertLess(way[-1][0], 220)
        self.assertGreater(way[-1][0], info.gap + 3)
        # it goes without a trace
        self.assertGreater(g.ours('ProceduralMesh', 'jump'), 5)
        self.set('jump', 0)
        self.settle()
        self.assertEqual(g.ours('ProceduralMesh', 'jump'), 0)
        self.set('jump', 2)  # the place is kept
        self.settle()
        self.assertGreater(g.ours('ProceduralMesh', 'jump'), 5)
        self.set('enabled', False)
        self.settle()
        self.assertEqual(g.ours('ProceduralMesh', 'jump'), 0)

    def test_the_start_is_where_the_car_stands(self):
        for x in (97, 60, 20, -200):  # at the edge, near it, far from it
            g = self.cliff(at=(x, 0), jumpCount=6)
            now = self.know(g)
            self.assertEqual(list(g.teleported.values())[:2], [x, 0])
            self.assertGreater(now.lip - x, 100, x)  # there is room for the run-up, also over the edge
            self.assertLess(now.lip - x, 320, x)
            self.assertEqual(now.info.cliff, x < -20)
            for x_ in range(int(x) - 7, int(now.lip), 3):
                self.assertIsNotNone(g.overlay(x_, 0, 'strip'), x_)
            self.assertIsNotNone(self.flight(g, now.info.speed / 3.6 / 1.07), x)
            for q in (-4.7, -2, 0, 2, 4.7):  # the start line, white, in front of the car
                self.assertAlmostEqual(g.overlay(x + 4.45, q, 'white'), g.overlay(x + 4.45, q, 'strip') + 0.03, delta=0.03)

    def test_hard_ground_down_to_the_bottom(self):
        g = self.cliff(jumpCount=6)
        now = self.know(g)
        info = now.info
        self.assertTrue(info.bottom)
        self.assertGreaterEqual(info.long, 380)
        self.assertAlmostEqual(g.overlay(now.last, 0, *GROUND), self.lua.eval(f'cliff({now.last}, 0)'), delta=0.8)  # one can drive on
        self.assertAlmostEqual(now.top - g.overlay(now.last, 0, *GROUND), info.down + 2.2, delta=1.5)
        height = lambda d, y: g.overlay(now.land + d, y, *GROUND)
        def rough(a, b, y):
            h = [height(d, y) for d in range(a - 2, b + 2)]
            return max(9 if None in (l, m, r) else abs(l - 2 * m + r) for l, m, r in zip(h, h[2:], h[4:]))  # None: the steep wall of a trench
        self.assertLess(max(rough(4, 40, y) for y in (-3, 0, 3)), 0.6)  # where it comes down
        for part in range(10):  # then no quiet place any more
            a = 44 + part * 34
            self.assertGreater(max(rough(a + 4, a + 32, y) for y in (-6, -3, 0, 3, 6)), 0.4, part)
        for d in range(0, 390, 7):  # no holes, never below the ground
            for y in range(-6, 7, 2):
                self.assertGreater(height(d + 0.5, y) + 0.3, self.lua.eval(f'cliff({now.land + d + 0.5}, {y})'), (d, y))
        self.assertGreater(height(5, 0) - height(250, 0), 40)  # downhill all the way
        self.assertLess(g.turned(), 3)  # a crooked face at the end of a trench may show only half of itself

    def test_a_deep_place_without_a_bottom(self):
        g = self.cliff('function(x, y) return x < 100 and 400 or 20 end')
        info = self.state().jumpInfo
        self.assertFalse(info.bottom)
        now = self.know(g)
        self.assertIsNotNone(g.overlay(now.last - 0.5, 1, 'red'))  # a barrier

    def test_a_broken_car_is_repaired_at_the_start(self):
        g = self.cliff(jumpCount=4)
        self.lua.execute("""spun, played, shows = {}, {}, 0
          ColorF = function(r, g, b, a) return { asLinear4F = function() return { r, g, b, a } end } end
          Engine = { Audio = { playOnce = function(_, name) played[#played + 1] = name end } }
          function car:resetBrokenFlexMesh() self.whole = true end
          function car:getRefNodeId() return 7 end
          function car:applyClusterVelocityScaleAdd(id, k, x, y, z) spun[#spun + 1] = { id, k, x, y, z } end
          local queue = car.queueLuaCommand
          function car:queueLuaCommand(text) if text:find('addParticle') then assert(loadstring(text)) self.sprayed = (self.sprayed or 0) + 1 else queue(self, text) end end
          local trigger = guihooks.trigger
          guihooks.trigger = function(name, data) if name == 'EndlessRoadsJump' and data.fixed then shows = shows + 1 else trigger(name, data) end end
          car.x, car.y, car.z, jumps, hops = 0, 0, 61, {}, 0""")
        g.frames(80)
        self.lua.execute('car.x, car.asked = -120, 0')  # it comes to the start
        for _ in range(4):
            g.M.onUpdate(0.03)
        self.assertGreater(g.car.asked, 0)  # it is asked at once how it is
        self.assertEqual((g.car.whole, g.shows, g.hops), (None, 0, 0))
        self.lua.execute('car.speed = vec3(8, 0, 0) M.repair(car:getId())')
        for _ in range(8):
            g.M.onUpdate(0.03)
        self.assertEqual((g.car.whole, g.shows), (None, 0))  # sparks fly, the car is still broken
        self.assertEqual(g.ours('TSStatic', 'repair'), 2)  # the green column
        self.assertAlmostEqual(g.barrier(), 0, delta=0.01)
        self.assertGreater(g.car.sprayed, 1)
        self.assertIn('Vehicle_Recover', g.played[1])
        for _ in range(10):
            g.M.onUpdate(0.03)
        self.assertEqual((g.car.whole, g.hops, g.shows), (True, 1, 1))  # half a second, and the panel shows it
        self.assertAlmostEqual(g.car.x, -120)  # where it was
        self.assertGreater(g.barrier(), 0)  # and the barrier begins to open
        self.lua.execute('car.speed = vec3(0, 0, 0) M.onVehicleResetted(car:getId())')
        g.frames(4)
        self.assertEqual([list(v.values()) for v in g.spun.values()], [[7, 1, 8, 0, 0]])  # it rolls on
        for _ in range(20):
            g.M.onUpdate(0.03)
        self.assertGreater(g.barrier(), 0.95)  # open
        for _ in range(100):
            g.M.onUpdate(0.03)
        self.assertEqual((g.shows, g.hops, g.ours('TSStatic', 'repair')), (1, 1, 0))
        # only at the start
        self.lua.execute('car.x, car.asked = 20, 0')
        for _ in range(100):
            g.M.onUpdate(0.03)
        self.assertEqual(g.car.asked, 0)
        self.assertAlmostEqual(g.barrier(), 0, delta=0.01)  # closed again
        # not when it is switched off, not another car
        self.lua.execute('car.asked, car.x = 0, -120 M.repair(car:getId() + 1)')
        self.set('mend', False)
        self.lua.execute('M.repair(car:getId())')
        g.frames(50)
        self.assertEqual((g.car.asked, g.hops, g.shows), (0, 1, 1))

    def test_the_barrier_at_the_start(self):
        for track in (1, 2):
            g = self.cliff(jump=track, jumpCount=4)
            self.lua.execute('car.x, car.y, car.z = 20, 0, 63')
            g.frames(120)
            self.assertAlmostEqual(g.barrier(), 0, delta=0.01)
            for q in (-4.5, -2, 2, 4.5):  # it lies across the road
                self.assertIsNotNone(g.overlay(-120 + 5.4 - 0.32, q, 'red', 'white'), q)
            self.lua.execute('car.x, car.z = -120, 61')  # nothing is broken
            for _ in range(20):
                g.M.onUpdate(0.03)
            self.assertAlmostEqual(g.barrier(), 0, delta=0.01)
            for _ in range(35):
                g.M.onUpdate(0.03)
            self.assertGreater(g.barrier(), 0.95)
            self.lua.execute('car.x = -80')
            for _ in range(60):
                g.M.onUpdate(0.03)
            self.assertAlmostEqual(g.barrier(), 0, delta=0.01)
            self.lua.execute('car.x, car.speed = -124, vec3(30, 0, 0)')  # who comes fast does not wait
            for _ in range(20):
                g.M.onUpdate(0.03)
            self.assertGreater(g.barrier(), 0.95)
            self.set('mend', False)
            self.lua.execute('car.x, car.speed = 0, vec3(0, 0, 0)')
            for _ in range(60):
                g.M.onUpdate(0.03)
            self.assertGreater(g.barrier(), 0.95)  # no repair, always open
            self.assertEqual(g.errors(), '')

    def test_nothing_solid_stays_under_the_open_barrier(self):
        for track in (1, 2):
            g = self.cliff(jump=track, jumpCount=4)
            self.assertGreater(len(list(g.baked.values())), 5)  # the road itself is solid
            self.assertEqual(g.solidBarrier(), 0)
            self.lua.execute('car.x, car.y, car.z = 20, 0, 63')
            g.frames(120)
            self.assertEqual((g.hiddenArms(), round(g.barrier(), 2)), (0, 0))  # it is there again, closed
            # another part of the mod has the physics read while it is closed
            self.set('roads', 1)
            self.settle()
            self.set('roads', 0)
            self.settle()
            self.assertEqual(g.solidBarrier(), 0)
            g.frames(120)
            self.assertEqual((g.hiddenArms(), round(g.barrier(), 2)), (0, 0))
            # another mod does: the way is free once the barrier has opened
            self.lua.execute('be.reloadCollision()')
            self.assertEqual(g.solidBarrier(), 2)
            n = g.calls.collision
            self.lua.execute('car.x, car.z = -120, 61')
            for _ in range(150):
                g.M.onUpdate(0.03)
            self.assertEqual((g.solidBarrier(), g.calls.collision, g.hiddenArms()), (0, n + 1, 0))  # read once more, not again and again
            self.assertGreater(g.barrier(), 0.95)
            # while Endless Summer works they are away, so it cannot come to that
            self.lua.execute("""car.x, car.z = 20, 63 atWork = true
              extensions = { isExtensionLoaded = function(n) return n == 'endlessSummer' end, endlessSummer = { keepFree = function() end, release = function() end, planting = function() return false end, working = function() return atWork end } }""")
            g.frames(100)
            self.assertEqual(g.hiddenArms(), 2)
            self.lua.execute('be.reloadCollision() atWork = false')
            g.frames(150)
            self.assertEqual((g.solidBarrier(), g.hiddenArms(), round(g.barrier(), 2), g.errors()), (0, 0, 0, ''))
            self.lua.execute('extensions = nil')

    def test_the_mod_finds_what_costs_frame_rate(self):
        g = self.cliff(jump=1, jumpCount=4)
        self.lua.execute("""createObject('GroundCover', 'meadow', {}) createObject('Forest'):registerObject('wood')
          createObject('ParticleEmitterNodeData', 'lightExampleEmitterNodeData1', {}) createObject('ParticleEmitterData', 'BNGP_51', {})
          jumpFile = require('ge/extensions/endlessRoads/jump')
          function seen(group) local n = 0 for _, name in ipairs(jumpFile.meshes(group)) do if scenetree.findObject(name).hidden ~= true then n = n + 1 end end return n end
          function low() local n = 0 for _, o in pairs(objects) do if o.class == 'ParticleEmitterNode' and (o.at or o.pos).z < -200 then n = n + 1 end end return n end
          function frameTime() return 0.008 + (seen('trains') > 0 and 0.006 or 0) + (seen('course') > 0 and 0.002 or 0) + (byName.wood.hidden ~= true and 0.004 or 0) + (g_smoke and low() == 0 and 0.003 or 0) end""")
        for group in ('track', 'course', 'trains', 'lava', 'cannons'):
            self.assertGreater(g.seen(group), 0, group)
        before = g.snapshot()
        hidden = self.lua.eval("function() local n = 0 for _, o in pairs(objects) do if o.hidden == true then n = n + 1 end end return n end")
        gone = hidden()
        g.M.findCost()
        self.assertTrue(self.state().test.busy)
        most = 0
        for _ in range(4000):
            g.frames(1)
            most = max(most, hidden())
            if not self.state().test.busy:
                break
        self.assertGreater(most, 20)
        test = self.state().test
        self.assertFalse(test.busy)
        found = {r.label: r.ms for r in test.results.list.values()}
        self.assertEqual(test.results.fps, 50)
        self.assertEqual(test.results.list[1].label, 'All of Endless Roads')
        self.assertEqual(test.results.list[2].label, 'Jump: trains or lorries')
        self.assertAlmostEqual(found['Jump: trains or lorries'], 6, delta=0.3)
        self.assertAlmostEqual(found['Trees and palms'], 4, delta=0.3)
        self.assertAlmostEqual(found['Jump: road after it'], 2, delta=0.3)
        self.assertAlmostEqual(found['Jump: cannons'], 0, delta=0.3)
        self.assertNotIn('Bridge', found)  # there is none
        self.assertEqual((hidden(), g.snapshot(), g.errors()), (gone, before, ''))
        # stopped half way, by the button, by a setting and by the end of the level
        for stop in ('M.findCost()', "M.set('slow', 1)", "M.set('jumpCount', 5) frames(3)", 'M.onEditorBeforeSaveLevel()'):
            self.settle()
            g.M.findCost()
            for _ in range(400):
                g.frames(1)
                if hidden() > gone:
                    break
            self.assertGreater(hidden(), gone, stop)
            self.lua.execute(stop)
            self.assertFalse(self.state().test.busy)
            self.assertLessEqual(hidden(), gone)

    GRASS = 'maxElements', 'radius', 'dissolveRadius', 'shapeCullRadius'

    def covers(self):
        return {o.name: [o.f[k + '#0'] for k in self.GRASS] for o in self.g.objects.values() if o['class'] == 'GroundCover'}

    def test_less_far_grass_as_much_of_it_near_the_car(self):
        g = self.cliff(build=False)
        self.set('meadow', 0)
        self.settle()
        self.lua.execute("""createObject('GroundCover', 'forest', { ['maxElements#0'] = '600000', ['radius#0'] = '80', ['dissolveRadius#0'] = '60.5', ['shapeCullRadius#0'] = '75' })
          createObject('GroundCover', 'small', { ['maxElements#0'] = '5000', ['radius#0'] = '20', ['dissolveRadius#0'] = '10' })
          createObject('GroundCover', 'bare', { ['radius#0'] = '80' })
          flushed = 0
          function flushGroundCoverGrids() flushed = flushed + 1 end""")
        before, map_ = self.covers(), g.snapshot()
        for level, reach in ((1, 32), (2, 22), (1, 32)):
            self.set('meadow', level)
            self.settle()
            now = self.covers()
            many, wide, fade, cull = map(float, now['forest'])
            self.assertEqual(wide, reach)
            self.assertAlmostEqual(many / wide ** 2, 600000 / 80 ** 2, delta=0.01 * 600000 / 80 ** 2)  # as dense as before
            self.assertAlmostEqual(fade / wide, 60.5 / 80, delta=0.01)
            self.assertAlmostEqual(cull / wide, 75 / 80, delta=0.01)
            self.assertEqual((now['small'], now['bare']), (before['small'], before['bare']))
            flushed = g.flushed
            # it is not planted again and again, and the map is not searched
            searched, setting = g.calls.search, g.calls.set
            g.frames(200)
            self.assertEqual((g.flushed, g.calls.search, g.calls.set), (flushed, searched, setting))
            self.assertIn('Grass', [s.label for s in self.state().steps.values()])
        self.lua.execute('M.onEditorBeforeSaveLevel()')  # the map is saved with what it had
        self.assertEqual(self.covers(), before)
        self.lua.execute('M.onEditorAfterSaveLevel()')
        self.settle()
        self.assertEqual(self.covers()['forest'][1], '32')
        self.set('enabled', False)
        self.settle()
        self.assertEqual((g.snapshot(), self.covers(), g.errors()), (map_, before, ''))

    def test_the_grass_of_endless_summer(self):
        g = self.cliff(build=False)
        self.both(g)
        g.A.set('enabled', True)
        for level, reach in ((1, 45), (2, 55), (3, 70)):
            g.A.set('grass', level)
            self.set('meadow', 0)
            self.rest(g)
            full = self.covers()
            self.assertGreaterEqual(len(full), 3)
            self.assertEqual({float(c[1]) for c in full.values()}, {reach})
            self.set('meadow', 1)
            self.rest(g)
            light = self.covers()
            self.assertEqual({c[1] for c in light.values()}, {'32'})
            for name, c in light.items():
                self.assertAlmostEqual(float(c[0]) / float(full[name][0]), (32 / reach) ** 2, delta=0.01)
            # it grows its own anew: those get small too
            g.A.set('flowers', level == 2)
            self.rest(g)
            g.frames(10)
            self.assertEqual({c[1] for c in self.covers().values()}, {'32'})
            g.A.set('flowers', True)
            self.rest(g)
            g.frames(10)
        # its plants go with it, and without this mod they are what they were
        self.set('enabled', False)
        self.rest(g)
        self.assertEqual(self.covers(), full)
        self.set('enabled', True)
        g.A.set('enabled', False)
        self.rest(g)
        self.assertEqual((self.covers(), g.errors()), ({}, ''))

    def test_the_sky_road_plan(self):
        """The straight road over lava: ten challenges one after the other, the finish at the end, the levels change only the balls"""
        self.start()
        self.lua.execute("""
          local sky = require('ge/extensions/endlessRoads/sky')
          local course = require('ge/extensions/endlessRoads/course')
          assert(#sky.CHALLENGES == 10 and #sky.LEVELS == 3)
          local p = sky.plan(1)
          assert(p.challenges == 10 and p.ends and p.first == 0)
          assert(p.long == p.plain + 10 * course.PART + 40 and p.finish == p.long - 20)
          local bad = 0
          for d = 0, p.long, 0.5 do
            local z = p.surface(d, 0)
            if z ~= z or math.abs(z) > 50 then bad = bad + 1 end
          end
          assert(bad == 0)
          -- each challenge is different from the flat road before it
          for k = 0, 9 do
            local d = p.plain + k * course.PART + 20
            assert(math.abs(p.surface(d, 0)) > 0.01 or k == 0, 'flat at challenge ' .. k)
          end
          assert(math.abs(p.surface(p.plain - 5, 0)) < 0.01)  -- the flat part before the challenges
          assert(sky.plan(2).speed > sky.plan(1).speed and sky.plan(3).speed > sky.plan(2).speed)
          assert(sky.plan(2).long == p.long)  -- the same way for every level
        """)

    def test_the_finish_is_said_once(self):
        """FINISH comes when the car is down past the end of the way, once, and again after a new jump"""
        g = self.start()
        self.lua.execute("""
          said = {}
          guihooks.trigger = function(name, data) if name == 'EndlessRoadsFinish' then said[#said + 1] = data.text end end
          local course = require('ge/extensions/endlessRoads/course')
          local p = { x = 0, y = 0, tx = 1, ty = 0, first = 10, long = 100, ends = true, surface = function() return 5 end }
          local function car(s, z) return { getPosition = function() return vec3(s, 0, z) end } end
          assert(not course.finish(p, car(50, 5)))      -- still on the way
          assert(not course.finish(p, car(111, 20)))    -- in the air
          assert(not course.finish({ x = 0, y = 0, tx = 1, ty = 0, first = 10, long = 100, ends = false, surface = p.surface }, car(111, 5)))
          assert(course.finish(p, car(111, 5)))         -- down, past the end
          assert(not course.finish(p, car(112, 5)))     -- only once
          course.reset()
          assert(course.finish(p, car(111, 5)))
          assert(#said == 2 and said[1] == 'FINISH')
        """)

    def test_grass_and_a_land(self):
        """Nothing grows on a land, whatever is clicked, and all comes back as it was"""
        g = self.drive(begin=False)
        self.set('meadow', 0)
        self.lua.execute("createObject('GroundCover', 'forest', { ['maxElements#0'] = '600000', ['radius#0'] = '80', ['dissolveRadius#0'] = '60' })")
        before = self.covers()
        g.M.record()
        g.roll(22, 0, 300, None)
        g.M.record()
        self.settle()
        many = lambda: self.covers()['forest'][0]
        for level in (1, 0, 2):
            self.set('meadow', level)
            self.settle()
            grown = many()
            self.set('scene', 4)
            self.settle()
            self.assertEqual(many(), '0')
            for other in (0, 1, 2, level):
                self.set('meadow', other)
                self.settle()
                g.frames(60)
                self.assertEqual(many(), '0')
            self.set('scene', 0)
            self.settle()
            self.assertEqual(many(), grown)
        self.set('scene', 4)
        self.settle()
        self.set('enabled', False)
        self.settle()
        self.assertEqual((self.covers(), g.errors()), (before, ''))

    def test_the_smoke_can_be_switched_off(self):
        g = self.cliff(build=False)
        self.lua.execute("""createObject('ParticleEmitterNodeData', 'lightExampleEmitterNodeData1', {}) createObject('ParticleEmitterData', 'BNGP_51', {})
          function columns() local up, down = 0, 0 for _, o in pairs(objects) do if o.class == 'ParticleEmitterNode' then if (o.at or o.pos).z < -200 then down = down + 1 else up = up + 1 end end end return up, down end""")
        self.set('smoke', False)
        g.M.jumpHere()
        self.settle()
        self.assertEqual(g.columns(), (0, 2))
        self.set('smoke', True)
        self.assertEqual(g.columns(), (2, 0))
        self.set('smoke', False)
        self.assertEqual(g.columns(), (0, 2))
        self.set('jump', 0)
        self.settle()
        self.assertEqual(g.columns(), (0, 0))

    def test_the_jump_goes_away_during_a_repair(self):
        g = self.cliff(jumpCount=4)
        self.lua.execute('Engine = { Audio = { playOnce = function() end } } hops = 0 M.repair(car:getId())')
        g.M.onUpdate(0.03)
        self.set('jump', 0)
        self.settle()
        self.assertEqual((g.hops, g.errors()), (0, ''))

    def test_what_the_car_is_told_at_the_start(self):
        self.start()
        lua = self.lua.execute("""local r = require('ge/extensions/endlessRoads/repair')
          sent, told = {}, {}
          local env = setmetatable({ obj = { getId = function() return 5 end, queueGameEngineLua = function(_, text) sent[#sent + 1] = text end,
              addParticleByNodesRelative = function(_, a, b, speed, kind) assert(a ~= b and speed < 0) told[#told + 1] = kind end },
            v = { data = { refNodes = { [0] = { ref = 1 } }, nodes = { { cid = 1 }, { cid = 2 }, { cid = 3 } } } },
            beamstate = { damage = 0 }, damageTracker = { getDamage = function(_, name) return dead and name == 'engineDisabled' end } }, { __index = _G })
          return function(text, damage) env.beamstate.damage = damage or 0 setfenv(assert(loadstring(text)), env)() return #sent end""")
        ask = self.lua.eval("require('ge/extensions/endlessRoads/repair').ASK")
        self.assertEqual((lua(ask, 0), lua(ask, 20), lua(ask, 5000)), (0, 0, 1))
        self.lua.execute('dead = true')
        self.assertEqual(lua(ask, 0), 2)
        self.assertIn('repair(5)', self.lua.globals().sent[1])
        self.lua.execute('M.repair(5)')  # without a jump nothing happens
        self.assertEqual(self.lua.globals().errors(), '')

    def test_every_number_and_kind_fits(self):
        g = self.cliff(jump=1, jumpCount=2, ring=True)
        gap = 0
        for kind in (1, 2):
            for count in (1, 5, 12):
                self.set('jump', kind)
                self.set('jumpCount', count)
                self.settle()
                self.assertIsNone(g.broken())
                now = self.know(g)
                info = now.info
                self.assertAlmostEqual(info.gap, 11 + count * (7.6 if kind == 1 else 7), delta=0.6)
                self.assertIsNotNone(self.flight(g, info.speed / 3.6 / 1.07), (kind, count))
                self.assertLess(info.speed, 215)
        self.set('jumpCount', 99)
        self.assertEqual(self.state().jumpCount, 12)

    def test_a_jump_on_flat_ground(self):
        g = self.cliff(self.FLAT, jump=2, jumpCount=5)
        now = self.know(g)
        self.assertFalse(now.info.cliff)
        self.assertGreater(now.lip, 60)  # the ramp is ahead of the car
        self.assertIsNotNone(self.flight(g, now.info.speed / 3.6 / 1.07))
        # the way down leads through the lava, the road is safe
        self.fly(g, now.info.speed / 3.6, 25)
        self.assertGreater(g.car.x, now.lip + now.info.gap + 60)
        self.assertEqual(len(g.car.told), 0)
        self.lua.execute(f'car.y = 16 car.x = {now.land + 30} car.z = cliff(car.x, 0) + 0.6')
        g.frames(2)
        self.assertEqual(len(g.car.told), 1)

    def test_no_jump_where_there_is_no_room(self):
        # a hill ahead
        g = self.cliff('function(x, y) return 20 + math.max(0, x + 40) * 0.8 end')
        self.assertIn('too high', self.state().jumpProblem)
        self.assertEqual(g.ours('ProceduralMesh', 'jump'), 0)
        self.assertFalse(self.state().jumpBusy)
        # no car
        g = self.cliff(build=False)
        self.lua.execute('car = nil M.jumpHere()')
        self.assertIn('Stop the car', self.state().jumpProblem)

    def test_the_jump_is_found_again_on_its_map_only(self):
        g = self.cliff()
        self.assertGreater(g.ours('ProceduralMesh', 'jump'), 0)
        self.lua.execute('M.onClientEndMission()')
        self.assertEqual(g.ours('ProceduralMesh', 'jump'), 0)
        self.lua.execute("mission = '/levels/other/main.level.json' teleported = nil M.onClientStartMission()")
        self.settle()
        self.assertEqual(g.ours('ProceduralMesh', 'jump'), 0)
        self.assertFalse(self.state().jumpPlace)
        self.lua.execute("M.onClientEndMission() mission = '/levels/johnson_valley/main.level.json' car.x, car.y = 0, 300 M.onClientStartMission()")
        self.settle()
        self.assertGreater(g.ours('ProceduralMesh', 'jump'), 0)
        self.assertIsNone(g.teleported)  # the car is somewhere else, so it stays there

    def test_pressed_twice(self):
        g = self.cliff()
        made = lambda: [o.id for o in g.objects.values() if getattr(o, 'parts', None)]
        first = made()
        now = self.know(g)
        self.lua.execute(f'car.x = {now.land + 60} car.z = overlay(car.x, 0, "road", "line") + 0.5')
        g.M.jumpHere()  # high up on the way down: it would fall
        self.settle()
        self.assertIn('stands on the jump', self.state().jumpProblem)
        self.assertEqual(made(), first)
        self.lua.execute('car.x = -120 car.z = 61')
        g.M.jumpHere()  # on the start line: the same again
        self.settle()
        self.assertIsNone(self.state().jumpProblem)
        self.assertEqual(len(made()), len(first))
        self.assertNotEqual(made(), first)
        self.lua.execute('car.x, car.y, car.z = -100, 60, cliff(-100, 60)')
        g.M.jumpHere()  # somewhere else: it starts there
        self.settle()
        self.assertIsNone(self.state().jumpProblem)
        self.assertEqual(list(g.teleported.values())[:2], [-100, 60])
        self.assertIsNone(g.overlay(-120, 0, 'strip'))

    def test_houses_below_the_jump_go_and_come_back(self):
        g = self.cliff(build=False)
        self.lua.execute("""things = {}
          for i, t in ipairs({ { 260, 0, 'house' }, { 300, 20, 'wall' }, { 280, 0, 'cliff_big' }, { 260, 300, 'house' }, { -40, 200, 'house' } }) do
            things[i] = put(t[1], t[2], cliff(t[1], t[2]) + 2, t[3], {})
            things[i].f.collisionType = 'Collision Mesh'
            things[i].hidden = false
          end
          function gone() local s = '' for _, o in ipairs(things) do s = s .. (o.hidden and o.f.collisionType == 'None' and 'x' or not o.hidden and o.f.collisionType == 'Collision Mesh' and '.' or '?') end return s end""")
        self.assertEqual(g.gone(), '.....')
        g.M.jumpHere()
        self.settle()
        self.assertEqual((g.gone(), g.errors()), ('xx...', ''))
        self.set('jump', 0)
        self.settle()
        self.assertEqual(g.gone(), '.....')
        self.set('jump', 1)
        self.settle()
        self.assertEqual(g.gone(), 'xx...')
        self.lua.execute('M.onEditorBeforeSaveLevel()')  # the map is saved as it was
        self.assertEqual(g.gone(), '.....')
        self.lua.execute('M.onEditorAfterSaveLevel()')
        self.settle()
        self.assertEqual((g.gone(), g.errors()), ('xx...', ''))
        self.lua.execute('things[1]:delete() M.set("jump", 0)')  # one was taken away in the editor meanwhile
        self.settle()
        self.assertEqual((g.gone()[1:], g.errors()), ('....', ''))

    def test_nothing_of_the_forest_stands_in_the_way(self):
        for _ in (1,):
            g = self.cliff(build=False)
            self.lua.execute("""local f = byName.theForest
              pine, stone = levelFile[1][1], levelFile[3][1]
              local n = 0
              for x = -160, 560, 12 do for y = -120, 120, 12 do
                n = n + 1
                f:createNewItem(n % 7 == 0 and stone or pine, { p = vec3(x, y, 0) }, 1)
              end end
              function count(all)
                local n = 0
                for _, o in pairs(objects) do if o.class == 'Forest' then for _, i in pairs(o.items) do
                  local p = i:getPosition()
                  if all or math.abs(p.y) < 7 and p.x > -126 and p.x < 400 or math.abs(p.y) < 38 and p.x > 100 and p.x < 125 then n = n + 1 end
                end end end
                return n
              end""")
            total, there = g.count(True), g.count()
            self.assertGreater(there, 50)
            g.M.jumpHere()
            self.settle()
            self.assertEqual(g.count(), 0)
            self.assertGreater(g.count(True), total * 0.3)  # only what is in the way
            self.settle()
            self.assertEqual(g.count(), 0)
            self.set('jumpCount', 2)
            self.settle()
            self.set('jump', 0)
            self.settle()
            self.settle()
            self.assertEqual((g.count(True), g.count()), (total, there))
            self.set('jump', 1)
            self.settle()
            self.assertEqual(g.count(), 0)
            self.lua.execute('M.onEditorBeforeSaveLevel()')  # the map is saved with all its trees
            self.assertEqual((g.count(True), g.count()), (total, there))
            self.assertEqual(g.errors(), '')

    def fly(self, g, speed, until=8, side=0, step=0.02):
        """Drives from the start line and jumps, as the game would. Leaves the car where it ends"""
        now = self.know(g)
        car, x, vx, vz, z, flying = g.car, now.lip - 30, speed, 0, 0, False
        t = 0
        while not flying or t < until:
            dt = step * g.pace
            x += vx * dt
            if x < now.lip:
                z = (g.overlay(x, side, 'strip') or 0) + 0.55
            else:
                if not flying:
                    flying, t = True, 0
                    vx, vz = speed * 0.9858, speed * 0.1676
                vz -= 9.81 * dt
                z += vz * dt
                floor = g.overlay(x, side, 'strip', 'iron', 'rubber', *GROUND) or self.lua.eval(f'cliff({x}, {side})')
                if z < floor + 0.55 and x > now.lip + 1:
                    z, vz, vx = floor + 0.55, 0, vx * 0.99
            t += step
            car.x, car.y, car.z = x, side, z
            car.speed = g.vec3(vx, 0, vz)
            g.M.onUpdate(step)
        return x - now.lip

    def test_slow_motion_and_the_metres(self):
        g = self.cliff(jumpCount=4, slow=2)
        speed = self.state().jumpInfo.speed / 3.6
        self.fly(g, speed, 12)
        self.assertEqual(list(g.wished.values()), [0.25, 1])  # slow in the air, then as before
        flying, landed = [dict(j.items()) for j in g.jumps.values()]
        self.assertTrue(flying['flying'])
        self.assertTrue(landed['landed'] and landed['record'])
        self.assertAlmostEqual(landed['speed'], speed * 3.6, delta=3)
        first = landed['metres']
        self.assertGreater(first, self.state().jumpInfo.gap)
        self.assertEqual(self.state().jumpInfo.best, first)
        # again and faster, without slow motion
        self.set('slow', 0)
        self.lua.execute('wished, jumps = {}, {} M.jumpStart()')
        self.fly(g, speed * 1.2, 5)
        self.assertEqual(len(g.wished), 0)
        self.assertTrue(g.jumps[2].record and g.jumps[2].metres > first + 5)
        self.assertEqual(self.state().jumpInfo.best, g.jumps[2].metres)
        # too slow: it falls onto the trains
        self.set('slow', 1)
        self.lua.execute('wished, jumps = {}, {} M.jumpStart()')
        self.fly(g, speed * 0.55, 10)
        self.assertEqual(list(g.wished.values()), [0.5, 1])
        self.assertFalse(g.jumps[2].landed)
        self.assertLess(g.jumps[2].metres, self.state().jumpInfo.gap)

    def test_slow_motion_lasts_as_long_as_the_player_wants(self):
        g = self.cliff(jumpCount=12, slow=3)
        self.assertEqual(self.state().slowTime, 2)
        for seconds in (2, 1, 4):
            self.set('slowTime', seconds)
            self.lua.execute('pace, wished = 1, {} M.jumpStart()')
            self.fly(g, 40, seconds - 0.1)
            self.assertEqual(g.pace, 0.125, seconds)
            self.fly(g, 40, seconds + 0.1)
            self.assertEqual(g.pace, 1, seconds)
        self.set('slowTime', 0)
        self.assertEqual(self.state().slowTime, 1)
        self.set('slowTime', 100)
        self.assertEqual(self.state().slowTime, 15)

    def test_slow_motion_ends_with_a_reset(self):
        g = self.cliff(jumpCount=4, slow=3)
        for end in ('M.onVehicleResetted(car:getId())', "M.set('jump', 0)", 'M.onClientEndMission()', 'pace = 0.7'):
            self.lua.execute("pace, wished = 1, {} M.jumpStart()")
            self.fly(g, 35, 0.6)
            self.assertEqual(g.pace, 0.125, end)
            self.lua.execute(end)
            g.frames(5)
            self.assertEqual(g.pace, 0.7 if end == 'pace = 0.7' else 1, end)  # the player's own choice stays
            if 'jump' in end:
                self.set('jump', 1)
                self.settle()
            if 'Mission' in end:
                self.lua.execute('M.onClientStartMission()')
                self.settle()

    def test_a_pause_and_a_replay_are_left_alone(self):
        g = self.cliff(jumpCount=4, slow=2)
        self.fly(g, 35, 0.6)
        self.assertEqual(g.pace, 0.25)
        self.lua.execute('paused = true')
        g.frames(100)
        self.assertEqual(g.pace, 0.25)
        self.lua.execute('paused = false car.x = car.x + 40 car.z = car.z - 30')
        g.frames(30)
        self.assertEqual(g.pace, 1)
        self.lua.execute("M.jumpStart() wished, jumps, core_replay = {}, {}, { state = { state = 'playback' } }")
        self.fly(g, 35, 3)
        self.assertEqual((len(g.wished), len(g.jumps)), (0, 0))

    def test_a_car_burns_in_the_lava_of_the_jump(self):
        g = self.cliff(water=12)
        now = self.know(g)
        lava = self.lua.eval("""(function() local n = 0 for _, o in pairs(objects) do for _, p in ipairs(o.parts or {}) do
          if p.material == 'endlessRoads_jump_lava' then for _, v in ipairs(p.verts) do n = math.max(n, v.z + o.at.z) end end end end return n end)()""")
        self.assertGreater(lava, 12)
        self.lua.execute(f'car.x, car.y, car.z = {now.lip + 20}, 30, 16.2')
        g.frames(3)
        self.assertEqual(len(g.car.told), 1)  # once is enough
        self.assertIn('endlessRoads_lava.burn()', g.car.told[1])
        self.assertIn('endlessRoads_lava.water = false', g.car.told[1])
        self.lua.execute('M.onVehicleResetted(car:getId())')
        g.frames(1)
        self.assertEqual(len(g.car.told), 2)
        self.lua.execute('car.z = 40')
        g.frames(1)
        self.lua.execute('car.x = -50 car.z = 60')
        g.frames(2)
        self.assertEqual(len(g.car.told), 2)

    def test_jumps_on_all_kinds_of_ground(self):
        rng = random.Random(4)
        built = 0
        for _ in range(12):
            a, b, c, d = (rng.uniform(0, 1) for _ in range(4))
            drop, wide, turn = rng.choice((0, 6, 25, 90)), rng.uniform(1, 25), rng.uniform(-3, 3)
            ground = f"""function(x, y)
              local s = x * math.cos({turn}) + y * math.sin({turn})
              local h = 150 + {a * 6} * math.sin(s * {0.01 + b * 0.04}) + {c} * math.sin(x * 0.4 + y * 0.3) + s * {(d - 0.5) * 0.1}
              return s < 5 and h or h - {drop} * math.min(1, (s - 5) / {wide})
            end"""
            g = self.cliff(ground, at=(0, 0), turn=turn - math.pi / 2, jump=rng.randint(1, 2), jumpCount=rng.randint(1, 12), ring=rng.random() < 0.5)
            self.assertEqual(g.errors(), '')
            state = self.state()
            self.assertTrue(state.jumpInfo or state.jumpProblem)
            built += state.jumpInfo is not None
        self.assertGreater(built, 8)

    def test_the_jump_can_fail_without_harm(self):
        g = self.cliff(build=False)
        self.lua.execute('local real = castRayStatic castRayStatic = function(...) if broke then error("no ray") end return real(...) end broke = true M.jumpHere()')
        self.settle()
        self.assertIn('no ray', g.errors())
        self.assertIn('could not be built', self.state().jumpProblem)
        self.assertEqual(g.ours('ProceduralMesh', 'jump'), 0)
        self.lua.execute('broke = false events = {}')
        g.M.jumpHere()
        self.settle()
        self.assertGreater(g.ours('ProceduralMesh', 'jump'), 0)

    def test_json_files(self):
        self.start()
        for path in MOD.rglob('*.json'):
            json.loads(path.read_text())
        for path in MOD.rglob('main.materials.json'):  # every picture a material names is there
            for name, material in json.loads(path.read_text()).items():
                self.assertEqual((material['name'], material['mapTo']), (name, name))
                for key, value in material['Stages'][0].items():
                    if key.endswith('Map'):
                        self.assertTrue((MOD / value.lstrip('/')).is_file(), value)

    def closed(self, at=(150, -1.5), turn=-math.pi / 2, **span):
        g = self.start()
        f = dict(way=0, x=-200, y=0, half=5.5, long=300, **span) if 'half' not in span else dict(way=0, x=-200, y=0, long=300, **span)
        self.lua.execute('newSpan({ ' + ', '.join(f'{k} = {v}' for k, v in f.items()) + f' }}) carOnSpan({at[0]}, {at[1]}) car.turn = {turn}')
        self.set('enabled', True)
        self.settle()
        g.M.closeHere()
        self.settle()
        return g

    def test_the_road_is_closed_behind_the_car(self):
        g = self.closed()
        self.assertEqual(g.errors(), '')
        info = self.state().closedInfo
        self.assertEqual((info.meteor, info.long), (True, 56))
        x, y = g.car.x, g.car.y
        # white lines in front, thin, on the road and from edge to edge, and nothing else there
        lines = [q / 4 for q in range(-24, 25) if g.overlay(x + 2.4 + 1.7 + 0.2, q / 4, 'white')]
        self.assertLess(lines[0], -4.8)
        self.assertGreater(lines[-1], 4.8)
        for q in lines:
            self.assertAlmostEqual(g.overlay(x + 4.3, q, 'white'), g.spanTop(x + 4.3, q) + 0.02, delta=0.03)
        parts = triangles = 0
        for o in g.objects.values():
            for p in (o.parts or {}).values() if o['class'] == 'ProceduralMesh' else ():
                parts, triangles = parts + 1, triangles + len(p.faces) // 3
                ahead = [v.x + o.at.x for v in p.verts.values() if v.x + o.at.x > x + 1.4]
                if p.material != 'endlessRoads_bridge_white':
                    self.assertEqual(ahead, [], p.material)
                elif ahead:
                    self.assertEqual(o.f['collisionType'], 'None')
        self.assertLess((parts, triangles), (30, 30000))  # cheap to draw
        self.assertEqual((g.ours('PointLight', 'closed'), g.ours('ParticleEmitterNode', 'closed') <= 2), (0, True))
        # nothing stands beside or right behind the car, and between it and the meteor only low things
        for k in range(-24, 25, 4):
            self.assertIsNone(g.overlay(x + k / 10, y, 'concrete', 'red', 'crust', 'closed'), k)
        meteor = max(g.overlay(x - k, 0.3, 'crust') or 0 for k in range(3, 50))
        self.assertGreater(meteor, g.spanTop(x - 30, 0) + 3)
        # it goes without a trace, and comes back with the map
        self.assertGreater(g.ours('ProceduralMesh', 'closed'), 1)
        self.set('closed', False)
        self.settle()
        self.assertEqual((g.ours('ProceduralMesh', 'closed'), g.ours('PointLight', 'closed')), (0, 0))
        self.set('closed', True)
        self.settle()
        self.assertGreater(g.ours('ProceduralMesh', 'closed'), 1)
        self.lua.execute('M.onClientEndMission()')
        self.assertEqual((g.ours('ProceduralMesh', 'closed'), g.errors()), (0, ''))
        self.lua.execute('M.onClientStartMission()')
        self.settle()
        self.assertGreater(g.ours('ProceduralMesh', 'closed'), 1)

    def test_the_closed_road_follows_a_bend_and_a_crooked_car(self):
        for bend, half, turn in ((300, 4.2, -math.pi / 2), (120, 5, 0.9 - math.pi / 2), (300, 4.2, math.pi / 2)):
            g = self.closed(at=(140, 1), turn=turn, bend=bend, half=half)
            info = self.state().closedInfo
            self.assertEqual((g.errors(), info.meteor), ('', True), bend)
            for o in g.objects.values():  # the barriers and the lines stay on the bridge
                for p in (o.parts or {}).values() if o['class'] == 'ProceduralMesh' else ():
                    if p.material in ('endlessRoads_jump_closed', 'endlessRoads_bridge_white', 'endlessRoads_jump_lava'):
                        for v in list(p.verts.values())[::7]:
                            s, q = g.spanAt(v.x + o.at.x, v.y + o.at.y)
                            self.assertLess(abs(q), half + 0.9, (bend, p.material, s - 140))

    def test_the_closed_road_with_little_room(self):
        g = self.closed(at=(14, 0), z='function() return 40 end')  # the bridge ends 14 m behind the car
        info = self.state().closedInfo
        self.assertEqual((info.meteor, g.errors()), (None, ''))
        self.assertGreater(g.ours('ProceduralMesh', 'closed'), 0)
        self.lua.execute('car.z = car.z + 30 M.closeHere()')  # in the air
        self.settle()
        self.assertIn('road', self.state().closedProblem)
        self.assertEqual((g.ours('ProceduralMesh', 'closed'), g.errors()), (0, ''))

    def test_a_flat_road_is_as_wide_as_the_map_says(self):
        for known, wide in ((True, 4), (False, 7)):
            g = self.start()
            self.lua.execute("""newCar(-300, 0) car.z = 10 cliff = function() return 10 end car.turn = -math.pi / 2
              map = %s and { findClosestRoad = function() return 'a', 'b' end,
                getMap = function() return { nodes = { a = { pos = vec3(-900, 0, 10), radius = 4 }, b = { pos = vec3(900, 0, 10), radius = 4 } } } end } or nil""" % str(known).lower())
            self.set('enabled', True)
            self.settle()
            g.M.closeHere()
            self.settle()
            lines = [q / 4 for q in range(-40, 41) if g.overlay(-300 + 4.3, q / 4, 'white')]
            self.assertAlmostEqual(lines[-1], wide, delta=0.4)
            self.assertEqual((self.state().closedInfo.meteor, g.errors()), (True, ''))

    def test_a_new_bridge_below_the_closed_road(self):
        g = self.closed()
        solid = lambda: g.ours('ProceduralMesh', 'closed')
        self.lua.execute("""local b = require('ge/extensions/endlessRoads/bridge') local start = b.start
          seen = {} b.start = function(...) seen[#seen + 1] = ours('ProceduralMesh', 'closed') return start(...) end""")
        self.assertGreater(solid(), 1)
        self.set('bridge', 4)
        self.settle()
        self.assertEqual((list(g.seen.values())[-1], g.errors()), (0, ''))  # it is measured without the scene on it
        self.assertGreater(solid(), 1)

    def test_objects_that_go_while_the_map_is_searched(self):
        self.bridge()
        g = self.lua.globals()
        self.lua.execute("""things = {}
          for i = 1, 40 do things[i] = put(-100 + i * 20, -300, 8, 'pier_' .. i) end
          local find = scenetree.findObjectById
          looked = 0
          scenetree.findObjectById = function(id) -- slow, and with each look one of the last is taken away
            looked, now = looked + 1, now + 0.01
            local last = table.remove(things)
            if last and looked > 3 then last:delete() end
            return find(id)
          end""")
        self.set('keep', True)
        g.frames(400)
        self.assertGreater(g.looked, 5)
        self.assertEqual(g.errors(), '')
    # another scene round the same drive --------------------------------------------------------

    HILLS = """function(x, y)
      local z = 60 + 6 * math.sin(x * 0.012) + 5 * math.sin(y * 0.02 + 1) + 0.25 * math.sin(x * 0.3 + y * 0.2)
      if x > 180 and x < 200 and math.abs(y - way(x)) < 5 then z = z + (x - 180) * 0.2 end
      return z + math.max(0, math.abs(y - way(x)) - 30) * 0.25
    end"""

    def drive(self, speed=22, stop=400, begin=True, crash=None):
        """Records a drive over hills and a ramp, as the game would run it"""
        g = self.start()
        self.lua.execute(f"function way(x) return 45 * math.sin(x * 0.011) end cliff = {self.HILLS}" + """
          newCar(0, 0) car.speed = vec3(0, 0, 0) car.z = cliff(0, 0) + 0.5
          function car:getVelocity() return self.speed end
          function car:getInitialLength() return 4.4 end
          quatFromDir = function(d) return d end
          spawn = { safeTeleport = function(c, p, way) teleported = { p.x, p.y, p.z, way.x, way.y } end }
          core_replay = { state = { state = 'inactive' }, loadFile = function(f) played = f end,
            startRecording = function() core_replay.state.state = 'recording' return { success = true, filename = 'replays/x.rpl' } end,
            stopRecording = function() core_replay.state.state = 'inactive' end }
          files['replays/x.rpl'] = 'x'
          function roll(speed, from, stop, crash)
            local x, vz, z = from, 0, cliff(from, way(from)) + 0.5
            while x < stop do
              local d = 0.05
              local px, py = x, way(x)
              x = x + speed * d / math.sqrt(1 + ((way(x + 0.1) - way(x)) * 10) ^ 2)
              local y = way(x)
              vz = vz - 9.81 * d
              local ground, next = cliff(x, y) + 0.5, z + vz * d
              if next <= ground then vz, next = math.max(-8, (ground - z) / d), ground end
              car.speed, z = vec3((x - px) / d, (y - py) / d, vz), next
              car.x, car.y, car.z, car.turn = x, y, z, math.atan2(y - py, x - px) - math.pi / 2
              M.onUpdate(d, d)
              if crash and x > crash then crash, speed = nil, speed * 0.2 end
            end
          end
          for i, t in ipairs({ { 200, 75, 'house' }, { 104, way(104), 'bridge_x' }, { 200, 300, 'house' } }) do -- one beside the way, one it drives on, one far away
            things = things or {}
            things[i] = put(t[1], t[2], cliff(t[1], t[2]) + 1, t[3], {})
            things[i].f.collisionType, things[i].hidden = 'Collision Mesh', false
          end
          function gone() local s = '' for _, o in ipairs(things) do s = s .. (o.hidden and 'x' or '.') end return s end
          createObject('GroundCover', 'meadow', { ['maxElements#0'] = '5000' })""")
        self.set('enabled', True)
        self.settle()
        if begin:
            g.M.record()
            self.assertTrue(self.state().drive.recording)
            self.assertEqual(g.core_replay.state.state, 'recording')
            g.roll(speed, 0, stop, crash)
            g.M.record()
        return g

    # is a triangle solid and near (x, y), not far above the ground? And: how high is what the land has above the ground there, or nil
    SOLID = """function(x, y, near) for _, o in pairs(objects) do if o.parts and o.f.collisionType ~= 'None' then for _, p in ipairs(o.parts) do for i = 1, #p.faces do
      local v = p.verts[p.faces[i].v + 1] if math.sqrt((v.x + o.at.x - x) ^ 2 + (v.y + o.at.y - y) ^ 2) < near and v.z + o.at.z < cliff(x, y) + 5 and v.z + o.at.z > cliff(v.x + o.at.x, v.y + o.at.y) - 0.4 then return true end end end end end return false end"""
    ABOVE = """function(x, y) local best = nil for _, o in pairs(objects) do for _, p in ipairs(o.parts or {}) do
      local f = p.faces for i = 1, #f, 3 do local a, b, c = p.verts[f[i].v + 1], p.verts[f[i + 1].v + 1], p.verts[f[i + 2].v + 1]
        local px, py = x - o.at.x, y - o.at.y local d = (b.y - c.y) * (a.x - c.x) + (c.x - b.x) * (a.y - c.y)
        if math.abs(d) > 1e-9 then local u, v = ((b.y - c.y) * (px - c.x) + (c.x - b.x) * (py - c.y)) / d, ((c.y - a.y) * (px - c.x) + (a.x - c.x) * (py - c.y)) / d
          if u >= 0 and v >= 0 and u + v <= 1 then best = math.max(best or -1000, u * a.z + v * b.z + (1 - u - v) * c.z + o.at.z) end end end end end return best and best - cliff(x, y) end"""
    LANDS = ('canyon', 'snow', 'volcano', 'dunes', 'green')

    def test_a_drive_gets_another_land(self):
        g = self.drive()
        before = g.snapshot()
        grip = None
        d = self.state().drive
        self.assertEqual((d.recording, d.replay, d.stands, d.problem), (False, True, False, None))
        self.assertAlmostEqual(d.metres, 425, delta=15)
        self.assertEqual(len(d.jumps), 1)  # off the ramp, nowhere else
        self.assertAlmostEqual(d.jumps[1][1], 79, delta=3)
        self.assertGreater(d.jumps[1][2], 12)
        solid, above, way = self.lua.eval(self.SOLID), self.lua.eval(self.ABOVE), self.lua.eval('way')
        shown = lambda: {k: v for k, v in g.shown.items()}
        old = shown()
        for kind, name in enumerate(self.LANDS, 1):
            self.lua.execute('calls.collision = 0')
            self.set('scene', kind)
            self.settle()
            self.assertEqual(g.errors(), '')
            self.assertEqual((self.state().drive.stands, g.M.land()), (True, kind))
            self.assertGreater(g.calls.collision, 0)
            self.assertEqual((g.gone(), g.byName['meadow'].f['maxElements#0']), ('x..', '0'))
            self.assertEqual((g.turned(), g.broken()), (0, 0))
            names = {p.material for o in g.objects.values() if o['class'] == 'ProceduralMesh' for p in o.parts.values()}
            self.assertEqual({n.split('_land_')[1].split('_')[0] for n in names if '_land_' in n}, {name})
            # nothing solid where the wheels run and where the car flew, and the ground there is the map's own
            for x in range(4, 395, 13):
                self.assertFalse(solid(x, way(x), 9), (name, x))
                self.assertIsNone(above(x, way(x) + 3))
            # it begins below the ground, so there is no edge, and further off it is high
            sides = [above(x, way(x) + q) for x in range(20, 380, 30) for q in (-17, 17)]
            self.assertLess(min(v for v in sides if v is not None), 0.5)
            far = [above(x, way(x) + q) for x in range(20, 380, 30) for q in (-90, 90)]
            self.assertTrue(all(v is not None for v in far))
            self.assertGreater(max(far), 9)
            # all the ground of the map has the same picture, and the wheels feel what they felt
            self.assertEqual({v.split('/')[-1].split('_b_')[0] for v in shown().values()}, {'es_' + name})
            now = {k: g.grip[k] for k in ('dirt_road', 'dirt_loose', 'desert_sand')}
            self.assertEqual(now, grip or now)
            grip = now
            self.assertEqual(self.state().grounds, '')
        g.M.play()
        self.assertEqual(g.played, 'replays/x.rpl')
        g.M.sceneStart()
        self.assertLess(max(abs(v) for v in list(g.teleported.values())[:2]), 1.3)  # where it began
        self.assertGreater(g.teleported[4], 0.8)  # and the same way
        # the grass of Endless Summer that comes later goes too, and all is as before without the land
        self.lua.execute("createObject('GroundCover', 'later', { ['maxElements#0'] = '700' })")
        g.frames(60)
        self.assertEqual(g.byName['later'].f['maxElements#0'], '0')
        self.lua.execute("M.onEditorBeforeSaveLevel()")
        self.assertEqual((g.gone(), g.byName['later'].f['maxElements#0'], g.ours('ProceduralMesh', 'scene')), ('...', '700', 0))
        self.lua.execute("M.onEditorAfterSaveLevel()")
        self.settle()
        self.assertGreater(g.ours('ProceduralMesh', 'scene'), 5)
        self.set('scene', 0)
        self.settle()
        self.lua.execute("byName.later:delete()")
        self.assertEqual((g.ours('ProceduralMesh', 'scene'), g.M.land(), g.snapshot(), shown()), (0, None, before, old))

    def test_the_roads_and_a_land(self):
        """The chosen road is there again when the land goes"""
        g = self.drive(stop=120)
        self.set('roads', 5)
        self.settle()
        self.assertIn('es_concrete_b', g.shown['dirt_road'])
        self.set('scene', 2)
        self.settle()
        self.assertEqual((g.errors(), 'es_snow_b' in g.shown['dirt_road'], 'es_snow_b' in g.shown['desert_sand']), ('', True, True))
        self.set('scene', 0)
        self.settle()
        self.assertEqual(('es_concrete_b' in g.shown['dirt_road'], g.shown['desert_sand'], g.grip['dirt_road']), (True, '/levels/x/desert_sand.png', 'ASPHALT'))

    def test_the_volcanoes_have_lava(self):
        g = self.drive()
        self.set('scene', 3)
        self.settle()
        lava = [(v.x + o.at.x, v.y + o.at.y) for o in g.objects.values() if o['class'] == 'ProceduralMesh' for p in o.parts.values() if p.material == 'endlessRoads_jump_lava' for v in p.verts.values()]
        self.assertGreater(len(lava), 300)
        way = self.lua.eval('way')
        self.assertGreater(min(abs(y - way(x)) for x, y in lava if 5 < x < 390), 12)  # none where the car drives

    def test_a_drive_is_kept_and_belongs_to_its_map(self):
        g = self.drive(stop=150)
        self.set('scene', 1)
        self.settle()
        self.lua.execute('M.onClientEndMission()')
        self.assertEqual((g.ours('ProceduralMesh', 'scene'), g.M.land()), (0, None))
        self.lua.execute("mission = '/levels/other/main.level.json' M.onClientStartMission()")
        self.settle()
        self.assertEqual((g.ours('ProceduralMesh', 'scene'), self.state().drive.metres), (0, None))
        self.lua.execute("M.onClientEndMission() mission = '/levels/johnson_valley/main.level.json'")
        self.load()  # the game was started again
        self.lua.execute('M.onClientStartMission()')
        self.settle()
        self.assertGreater(g.ours('ProceduralMesh', 'scene'), 5)
        self.lua.execute("files['replays/x.rpl'] = nil M.play()")
        self.assertIn('Record it again', self.state().drive.problem)
        # recording starts on the map as it is
        self.lua.execute("car.x, car.y = 0, 0 M.record()")
        self.assertEqual(self.state().scene, 0)
        self.settle()
        self.assertEqual(g.ours('ProceduralMesh', 'scene'), 0)
        g.roll(20, 0, 20, None)
        g.M.record()
        self.assertIn('too short', self.state().drive.problem)
        self.assertAlmostEqual(self.state().drive.metres, 157, delta=8)  # the old one stays

    def test_a_rock_stands_where_the_car_hit_something(self):
        g = self.drive(stop=170, crash=100)
        hits = self.g.files['settings/endlessRoads_scenes.json'].maps['/levels/johnson_valley/main.level.json'].hits
        self.assertEqual(len(hits), 5)
        self.set('scene', 1)
        self.settle()
        way = self.lua.eval('way')
        rock = [v.x + o.at.x for o in g.objects.values() if o['class'] == 'ProceduralMesh' for p in o.parts.values() if p.material == 'endlessRoads_land_canyon_rock' for v in p.verts.values()
            if abs(v.x + o.at.x - 100) < 9 and abs(v.y + o.at.y - way(100)) < 5]
        self.assertGreater(len(rock), 10)
        self.assertAlmostEqual(sum(rock) / len(rock), 100 + 2.9, delta=2)  # where its nose was

    def test_a_land_leaves_the_jump_alone(self):
        g = self.drive(begin=False)
        self.lua.execute('car.x, car.y, car.z, car.turn = -300, 200, cliff(-300, 200) + 0.4, -math.pi / 2 car.queueLuaCommand = function() end')
        self.set('jumpCount', 1)
        g.M.jumpHere()
        self.settle()
        jump = g.ours('ProceduralMesh', 'jump')
        self.assertGreater(jump, 5)
        g.M.record()
        self.lua.execute("way = function() return 200 end roll(25, -290, -90, nil) M.record()")
        self.set('scene', 1)
        self.settle()
        self.assertEqual((g.errors(), g.ours('ProceduralMesh', 'jump')), ('', jump))
        covers = self.lua.eval("require('ge/extensions/endlessRoads/jump').covers")
        inside = self.lua.eval("""function(covers) local n = 0 for _, o in pairs(objects) do if (o.name or ''):find('_scene_') then for _, p in ipairs(o.parts or {}) do for _, v in ipairs(p.verts) do
          if v.z + o.at.z > cliff(v.x + o.at.x, v.y + o.at.y) + 0.3 and covers(v.x + o.at.x, v.y + o.at.y) then n = n + 1 end end end end end return n end""")(covers)
        self.assertEqual(inside, 0)
        self.set('jumpCount', 2)  # both are built again, the land last
        self.settle()
        self.assertEqual((g.errors(), g.ours('ProceduralMesh', 'scene') > 0), ('', True))

    # the pin ------------------------------------------------------------------------------------

    def test_the_pin_brings_the_car_back(self):
        g = self.start()
        self.lua.execute("""newCar(10, 20) car.z, car.turn = 5, -math.pi / 2 told, sent, shots = {}, {}, 0
          quatFromDir = function(d, u) return { d = d, u = u } end
          spawn = { safeTeleport = function(c, p, q) shots = shots + 1 sent = { p.x, p.y, p.z, q.d.x, q.d.y, q.d.z, q.u.x, q.u.y, q.u.z } end }
          ui_message = function(t) told[#told + 1] = t end""")
        self.set('enabled', False)  # it works all the same
        self.assertFalse(self.state().pin)
        g.M.pinBack()
        self.assertEqual((g.shots, 'no place' in g.told[1]), (0, True))
        g.M.pin()
        self.assertTrue(self.state().pin)
        self.assertIn('saved', g.told[2])
        self.lua.execute('car.x, car.y, car.z, car.turn = 500, 600, 7, 0 M.pinBack()')
        for got, want in zip(g.sent.values(), (10, 20, 5.1, 1, 0, 0, 0, 0, 1)):
            self.assertAlmostEqual(got, want, places=5)
        # kept after the next start of the game, and only on its map
        self.lua.execute("mission = '/levels/other/main.level.json'")
        self.load()
        g.M.requestState()
        self.assertFalse(self.state().pin)
        self.lua.execute("mission = '/levels/johnson_valley/main.level.json' sent = {}")
        g.M.requestState()
        self.assertTrue(self.state().pin)
        g.M.pinBack()
        self.assertEqual((g.shots, g.sent[1]), (2, 10))
        # a car on its roof comes back on its wheels, on a slope it stands as the slope does
        self.lua.execute("""function car:getDirectionVectorUp() return vec3(0, 0, -1) end M.pin() M.pinBack()""")
        self.assertEqual((round(g.sent[5], 5), g.sent[6], g.sent[9]), (1, 0, 1))
        self.lua.execute("""function car:getDirectionVectorUp() return vec3(0, -0.3, 0.95) end M.pin() M.pinBack()""")
        self.assertEqual((g.sent[8], g.sent[9], g.shots), (-0.3, 0.95, 4))
        # while a replay runs the cars are its own; a broken file does no harm
        self.lua.execute("core_replay = { state = { state = 'playback' } } M.pinBack() core_replay = nil")
        self.assertEqual(g.shots, 4)
        self.lua.execute("files['settings/endlessRoads.json'].pins = { [mission] = { 1, 2 } }")
        self.load()
        g.M.requestState()
        g.M.pinBack()
        self.assertEqual((g.shots, self.state().pin, g.errors()), (4, False, ''))

    # what moves behind the jump, and the car that meets it ------------------------------------

    def soft_car(self, g):
        """Gives the car of the player parts, and runs push.lua in it"""
        push = (MOD / 'lua/vehicle/extensions/endlessRoads/push.lua').read_text()
        self.lua.globals().pushText = push
        self.lua.execute("""
          local cids, at = {}, {}
          for x = -2, 2 do for y = -1, 1 do for z = 0, 2 do local n = #cids + 1 cids[n] = { cid = n } at[n] = vec3(x * 1.1, y * 0.9, z * 0.6 - 0.2) end end end
          body = { hits = {}, got = vec3(0, 0, 0), heard = 0, kg = 1300 / #cids }
          local env
          local function queue(_, text) assert(loadstring(text))() end
          env = setmetatable({ v = { data = { nodes = cids } }, sounds = { playSoundOnceFollowNode = function() body.heard = body.heard + 1 end },
            obj = { getPosition = function() return car:getPosition() end, getNodePosition = function(_, n) return at[n] end, getNodeMass = function() return body.kg end,
              getNodeVelocityVector = function() return car.speed end, getInitialLength = function() return 4.4 end, getInitialWidth = function() return 1.8 end,
              getInitialHeight = function() return 1.4 end, queueGameEngineLua = queue,
              applyForceVectorTime = function(_, n, f, dt)
                assert(f.x == f.x and f.y == f.y and f.z == f.z and math.abs(f.x) + math.abs(f.y) + math.abs(f.z) < 1e9)
                local b = body.now or vec3(0, 0, 0)
                body.now = vec3(b.x + f.x * dt, b.y + f.y * dt, b.z + f.z * dt)
              end } }, { __index = _G })
          env._G = env
          env.extensions = { load = function(name)
            assert(name == 'endlessRoads_push')
            env[name] = setfenv(assert(loadstring(pushText)), env)()
            env[name].onExtensionLoaded()
          end }
          local before = car.queueLuaCommand
          function car:queueLuaCommand(text)
            if text:find('endlessRoads_push', 1, true) then body.told = (body.told or 0) + 1 setfenv(assert(loadstring(text)), env)() else before(self, text) end
          end
          extensions = extensions or {}
          extensions.endlessRoads = M
          core_camera.getPosition = function() return car:getPosition() end
          function ride(dt, meet) -- one frame of the game, then one of the car
            M.onUpdate(dt, dt)
            body.now = nil
            if env.endlessRoads_push then env.endlessRoads_push.updateGFX(dt) end
            if body.now then
              local n = body.now
              body.hits[#body.hits + 1] = { car.x, math.sqrt(n.x * n.x + n.y * n.y + n.z * n.z) / 1300, n.x / 1300, n.y / 1300, n.z / 1300 }
            end
          end
          function moving() -- how many things have moved
            local n = 0
            for _, o in pairs(objects) do if o.moved then n = n + 1 end end
            return n
          end""")

    def test_cannons_hit_the_car(self):
        g = self.cliff(jump=1, jumpCount=6)
        now = self.know(g)
        said = [e for e in g.events.values() if ' cannons, ' in e][-1]
        cannons = int(re.search(r'(\d+) cannons', said).group(1))
        self.assertGreater(cannons, 3)
        self.soft_car(g)
        self.lua.execute("function ride_on(from, to, side, speed) local x = from while x < to do local z = overlay(x, side, %s) or car.z - 0.55 car.x, car.y, car.z = x, side, z + 0.55 car.speed = vec3(speed, 0, 0) ride(0.02) x = x + speed * 0.02 end end" % ', '.join(f"'{m}'" for m in GROUND))
        met = []
        for side in (0, 5, -5):
            self.lua.execute('body.hits = {}')
            g.ride_on(now.land + 2, now.last - 5, side, 14)
            hits = [list(h.values()) for h in g.body.hits.values()]
            met += hits
            self.assertEqual(g.errors(), '')
        self.assertGreater(g.moving(), cannons * 2)  # the cannons and their balls
        self.assertGreater(len(met), 10)                          # it is hit now and then,
        self.assertGreater(len({round(h[0] / 25) for h in met}), 3)  # at several places,
        self.assertGreater(max(h[1] for h in met), 1.5)           # so that one feels it (metres per second for the whole car),
        self.assertLess(max(h[1] for h in met), 25)               # and no blow sends it to the moon
        self.assertGreater(g.body.heard, 2)
        # it stands still while the game is paused, and where nobody is near nothing is told to the car
        told = g.body.told
        g.car.x = -110
        g.car.y = 0
        for _ in range(5):
            g.ride(0.02)
        self.assertLess(g.body.told - told, 3)
        self.assertEqual(g.errors(), '')

    def test_a_ball_gives_no_more_than_it_has(self):
        g = self.cliff(jump=1, jumpCount=2)
        self.soft_car(g)
        self.lua.execute("""car.speed, car.x, car.y, car.z = vec3(0, 0, 0), 0, 500, 5
          extensions.endlessRoads = { struck = function(k, x, y, z) lost = (lost or 0) + x end }
          for i = 0, 60 do
            car:queueLuaCommand(string.format('if not endlessRoads_push then extensions.load("endlessRoads_push") end endlessRoads_push.near({%s})', i == 0 and '{3,-3.2,500,5.3,27,0,0,0.8,650}' or ''))
            if i == 0 then for _ = 1, 15 do ride(0.02) end end
          end""")
        got = sum(h[3] for h in g.body.hits.values()) * 1300
        self.assertGreater(got, 1500)
        self.assertLessEqual(got, 650 * 27)
        self.assertAlmostEqual(g.lost, got, delta=2)  # what the car got the ball has lost

    # with Endless Summer in the same game ------------------------------------------------------

    def both(self, g):
        """Loads Endless Summer beside it"""
        other = MOD.parents[1] / 'endless-summer/mod'
        g.package.path = f'{MOD}/lua/?.lua;{other}/lua/?.lua'
        g.realFile = lambda path: self.table(json.loads(((MOD if 'endlessRoads' in path else other) / path[1:]).read_text())) if path.startswith(('/art/endlessRoads/', '/art/endlessSummer/autumn')) else None
        g.summerText = (other / 'lua/ge/extensions/endlessSummer.lua').read_text()
        self.lua.execute("""
          local load, both = loadJsonMaterialsFile, {}
          function loadJsonMaterialsFile(path)
            if path:find('endlessSummer/tracks') then for _, n in ipairs({ 'print', 'road' }) do createObject('Material', 'endlessSummer_track_' .. n, { version = '1.5' }) end end
            if path:find('endlessSummer/grass') then createObject('Material', 'endlessSummer_grass', { version = '1.5' }) end
            return load(path)
          end
          local trigger = guihooks.trigger
          guihooks.trigger = function(name, data) if name == 'EndlessSummerState' then summerState = data elseif not name:find('^EndlessSummer') then trigger(name, data) end end
          extensions = setmetatable({ isExtensionLoaded = function(name) return both[name] ~= nil end }, { __index = function(_, name) return both[name] or error('the game would look for ' .. name) end })
          A = assert(loadstring(summerText))()
          both.endlessSummer, both.endlessRoads = A, M
          A.onExtensionLoaded()
          A.requestState()
          local update = M.onUpdate
          M.onUpdate = function(...) update(...) A.onUpdate(...) A.onPreRender(...) end
          function leave() A.onClientEndMission() M.onClientEndMission() end
          function arrive() A.onClientStartMission() M.onClientStartMission() end
          function alone() both.endlessSummer = nil M.onUpdate = update end
          function palms(x0, x1, half) -- plants in a strip along x: ours, and those of the map
            local ours, theirs = 0, 0
            for _, o in pairs(objects) do if o.class == 'Forest' then for _, i in pairs(o.items) do
              local p = i:getPosition()
              if p.x > x0 and p.x < x1 and math.abs(p.y) < half then if i.data.name:find('^endlessSummer') then ours = ours + 1 else theirs = theirs + 1 end end
            end end end
            return ours, theirs
          end
          local f, pine = byName.theForest, levelFile[1][1]
          for x = -160, 560, 12 do for y = -120, 120, 12 do f:createNewItem(pine, { p = vec3(x, y, 0) }, 1) end end""")

    def rest(self, g):
        """Until both are ready"""
        g.frames(70)
        for _ in range(12000):
            g.frames(1)
            if not g.lastState.busy and not g.summerState.busy and not g.lastState.drive.busy:
                return
        self.fail('they never get finished')

    def test_with_endless_summer(self):
        g = self.cliff(build=False)
        self.both(g)
        self.set('enabled', False)
        self.rest(g)
        before = g.snapshot()
        self.assertEqual(g.palms(-126, 400, 7)[0], 0)
        there = g.palms(-126, 400, 7)[1]
        self.assertGreater(there, 30)
        self.set('roads', 1)
        self.set('enabled', True)
        self.rest(g)
        g.M.jumpHere()
        self.rest(g)
        g.A.set('enabled', True)
        self.rest(g)
        self.assertEqual(g.errors(), '')
        self.assertIsNone(g.summerState.error)
        # each has painted its own grounds
        self.assertIn('es_asphalt_b_1024', g.shown['dirt_road'])
        self.assertIn('es_lush_b_1024', g.shown['desert_sand'])
        # palms grow, but none of them on the jump, and no tree of the map stands there
        self.assertEqual(tuple(g.palms(-126, 400, 7)), (0, 0))
        self.assertGreater(g.palms(-1000, 1000, 1000)[0], 200)
        # both begin with the map: Endless Summer waits for the jump
        self.lua.execute('leave()')
        bare = lambda text: [line for line in text.splitlines() if ' shows ' not in line]  # the picture of the ground goes with the map
        self.assertEqual(bare(g.snapshot()), bare(before))
        self.lua.execute('arrive()')
        first = None
        for _ in range(9000):
            g.frames(1)
            if first is None and g.palms(-1000, 1000, 1000)[0] > 0:
                first = g.ours('ProceduralMesh', 'jump')
            if first and not g.lastState.busy and not g.summerState.busy:
                break
        self.assertGreater(first or 0, 10)
        self.rest(g)
        self.assertEqual(tuple(g.palms(-126, 400, 7)), (0, 0))
        # without the summer the trees of the map are back, not on the jump. Without the jump there too
        g.A.set('enabled', False)
        self.rest(g)
        self.assertEqual(tuple(g.palms(-126, 400, 7)), (0, 0))
        self.assertGreater(g.palms(-1000, 1000, 1000)[1], 500)
        self.set('jump', 0)
        self.rest(g)
        self.assertEqual(tuple(g.palms(-126, 400, 7)), (0, there))
        self.set('enabled', False)
        self.rest(g)
        self.assertEqual((g.snapshot(), g.errors()), (before, ''))

    def test_a_land_in_the_summer(self):
        """Endless Summer leaves the ground and the plants alone as long as a land stands"""
        g = self.drive(begin=False)
        old = {k: v for k, v in g.shown.items()}
        self.both(g)
        g.A.set('enabled', True)
        self.rest(g)
        self.assertNotEqual({k: v for k, v in g.shown.items()}, old)
        summer = {k: v for k, v in g.shown.items()}
        g.M.record()
        g.roll(22, 0, 300, None)
        g.M.record()
        self.lua.execute("function plants() local n = 0 for _, o in pairs(objects) do if o.class == 'Forest' then for _, i in pairs(o.items) do local p = i:getPosition() if p.x > 0 and p.x < 300 and math.abs(p.y - way(p.x)) < 150 then n = n + 1 end end end end return n end")
        plants = g.plants()
        self.assertGreater(plants, 20)
        for kind in (2, 5):
            self.set('scene', kind)
            self.rest(g)
            self.assertTrue(self.state().drive.stands)
            self.assertEqual((g.plants(), g.errors()), (0, ''))
            self.assertEqual({v.split('/')[-1].split('_b_')[0] for v in g.shown.values()}, {'es_' + self.LANDS[kind - 1]})
            for o in g.objects.values():
                if o['class'] == 'GroundCover':
                    self.assertEqual(o.f['maxElements#0'], '0')
        self.set('scene', 0)
        self.rest(g)
        self.assertEqual((g.errors(), {k: v for k, v in g.shown.items()}), ('', summer))
        self.assertGreater(g.plants(), plants * 0.5)
        self.assertGreater(max(float(o.f['maxElements#0']) for o in g.objects.values() if o['class'] == 'GroundCover'), 1000)
        # and both off: the map is as it was
        g.A.set('enabled', False)
        self.set('enabled', False)
        self.rest(g)
        self.assertEqual({k: v for k, v in g.shown.items()}, old)


if __name__ == '__main__':
    unittest.main()
