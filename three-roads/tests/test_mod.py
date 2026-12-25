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
function ours(class, kind) local n = 0 for _, o in pairs(objects) do if o.class == class and (o.name or ''):find('^threeRoads_' .. (kind or 'track')) then n = n + 1 end end return n end
-- Our highest face over a point that is one of these materials and shows from above
function overlay(x, y, ...)
  local best
  for _, o in pairs(objects) do
    for _, part in ipairs(o.parts or {}) do
      local wanted = false
      for _, m in ipairs({ ... }) do wanted = wanted or part.material == 'threeRoads_track_' .. m end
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
      queueGameEngineLua = function(_, back) extensions = { threeRoads = M } assert(loadstring(back))() end } }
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
guihooks = { trigger = function(name, data) if name == 'ThreeRoadsState' then lastState = data elseif name == 'ThreeRoadsJump' then jumps[#jumps + 1] = data elseif name == 'ThreeRoadsPanel' then panels[#panels + 1] = data.hidden else lastTracks = data end end }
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
    if o and not o.loaded and not (o.name or ''):find('^threeRoads') and o.name ~= 'plants_grasses_v2' then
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
      for _, i in pairs(o.items) do if (i.data.name:find('^threeRoads') ~= nil) == ours then out[#out + 1] = i end end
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
      if o.f['material#0'] ~= 'threeRoads_grass' then out[#out + 1] = o.f['layer#0'] end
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
        g.realFile = lambda path: self.table(json.loads((MOD / path[1:]).read_text())) if path.startswith('/art/threeRoads/') else None
        g.hasJungle, g.jungleItems = jungle, JUNGLE_ITEMS
        plain = lambda t: {k: plain(v) for k, v in t.items()} if hasattr(t, 'items') else t
        def encode(t):
            t = plain(t)
            t['position'] = [t['position'][k] for k in (1, 2, 3)]
            return json.dumps(t)
        g.jsonEncode = encode
        g.jsonDecode = lambda text: self.lua.table_from(json.loads(text), recursive=True)
        g.package.path = str(MOD / 'lua/?.lua')
        self.source = (MOD / 'lua/ge/extensions/threeRoads.lua').read_text()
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

    # Three Roads: what it builds, and what follows the car --------------------------------

    FLAT = 'function(x, y) return 0.3 end'

    def road(self, level=1, at=(-120, 0), turn=-math.pi / 2, ground=None, build=True, **settings):
        """The car stands at `at` on the ground and looks along +x. build: the button is pressed."""
        g = self.start()
        self.lua.execute(f"""cliff = {ground or self.FLAT}
          newCar({at[0]}, {at[1]}) car.z = cliff(car.x, car.y) car.turn = {turn}
          car.speed = vec3(0, 0, 0) told = {{}}
          function car:getVelocity() return self.speed end
          function car:queueLuaCommand(text) told[#told + 1] = text end
          quatFromDir = function(d) return d end
          spawn = {{ safeTeleport = function(c, p, way) teleported = {{ p.x, p.y, p.z, way.x, way.y }} hops = (hops or 0) + 1 c.x, c.y, c.z = p.x, p.y, p.z end }}
          paused = false
          simTimeAuthority = {{ get = function() return paused and 0 or 1 end, getPause = function() return paused or false end,
            set = function(v) end, setInstant = function(v) end }}
          core_camera = {{ getPosition = function() return vec3(car.x, car.y, 5) end }}
          function chaserAt()
            local names = require('ge/extensions/threeRoads/track').meshes('chaser')
            local o = names[1] and scenetree.findObject(names[1])
            if not o or not o.at then return nil end
            return o.at.x, o.at.y, o.at.z
          end
          function know_track()
            local at = files['settings/threeRoads.json'].places[mission]
            local info = lastState.info
            local x0 = at[1]
            local lip
            for x = x0 + info.run - 40, x0 + info.run + 10, 0.2 do
              if overlay(x, 0, 'road') then lip = x end
            end
            local first
            for x = lip + 1, lip + info.gap + 60, 0.2 do
              if overlay(x, 0, 'road') then first = x break end
            end
            return {{ x0 = x0, lip = lip, first = first, stop = first + info.long - 0.1, info = info }}
          end
          function broken()
            for _, o in pairs(objects) do for _, p in ipairs(o.parts or {{}}) do
              for _, list in ipairs({{ p.verts, p.normals, p.uvs }}) do for _, c in ipairs(list) do for _, v in pairs(c) do
                if v ~= v or math.abs(v) > 1e5 then return p.material end
              end end end
            end end
          end""")
        self.set('level', level)
        for key, value in settings.items():
            self.set(key, value)
        self.set('enabled', True)
        self.settle()
        if build:
            g.M.buildHere()
            self.settle()
            self.assertIsNone(g.broken())
        return g

    def state(self):
        return self.lua.globals().lastState

    def info(self):
        state = self.state()
        return dict(state.info.items()) if state.info else None

    def ours(self, g):
        return g.ours('ProceduralMesh', '')

    def test_the_three_levels_get_bigger(self):
        made = []
        for level in (1, 2, 3):
            g = self.road(level=level)
            info = self.info()
            made.append(info)
            self.assertEqual(info['level'], level)
            self.assertEqual(info['chaser'], ('beach', 'wreck', 'boulder')[level - 1])
            self.assertEqual(g.errors(), '')
        self.assertEqual([i['gap'] for i in made], [24, 44, 76])
        self.assertTrue(made[0]['run'] < made[1]['run'] < made[2]['run'])
        self.assertTrue(made[0]['speed'] < made[1]['speed'] < made[2]['speed'])
        self.assertTrue(made[0]['long'] < made[1]['long'] < made[2]['long'])
        for i in made:
            self.assertTrue(80 <= i['speed'] <= 200, i)
        self.assertEqual({i['chaser'] for i in made}, {'beach', 'wreck', 'boulder'})

    def test_the_landing_is_flat_and_the_sides_match(self):
        g = self.road()
        k = g.know_track()
        prev, x = None, k['first'] + 4
        while x < k['stop'] - 4:
            z = g.overlay(x, 0, 'road')
            self.assertIsNotNone(z, x)
            if prev is not None:
                self.assertLessEqual(z, prev + 0.05, 'the landing goes up again at ' + str(x))
            prev = z
            for q in (2, 4):
                a, b = g.overlay(x, q, 'road'), g.overlay(x, -q, 'road')
                self.assertIsNotNone(a, (x, q))
                self.assertLess(abs(a - b), 0.05, (x, q))
            x += 2
        self.assertEqual(g.errors(), '')

    def test_every_track_ends_at_a_finish_line(self):
        for level in (1, 2, 3):
            g = self.road(level=level)
            k = g.know_track()
            self.assertIsNotNone(g.overlay(k['stop'] - 2, 0, 'race'), level)
            self.assertIsNotNone(g.overlay(k['stop'] - 3, 0, 'race'), level)
            white = g.overlay(k['stop'], 0, 'white')
            self.assertTrue(white and white > 1, (level, white))
            self.assertEqual(g.errors(), '')

    def test_the_chaser_follows_the_car_and_is_told_about_it(self):
        g = self.road()
        k = g.know_track()
        self.lua.execute(f"car.x = {k['x0'] + 40} car.z = overlay(car.x, 0, 'road') + 0.3")
        self.settle()
        x0 = g.chaserAt()
        self.assertIsNotNone(x0)
        g.frames(150)  # 7.5 seconds: it comes from behind the start line
        x1 = g.chaserAt()
        self.assertGreater(x1[0], x0[0] + 10, 'it did not come closer')
        self.assertTrue(0 < g.car.x - x1[0] < 10, (g.car.x, x1[0]))  # its nose is near the car
        told = [t for t in g.told.values() if 'threeRoads_push.near({1,' in t]
        self.assertTrue(told, 'the car was not told about what follows it')
        self.assertTrue(all(re.search(r'near\(\{1,-?\d', t) for t in told))
        self.assertEqual(g.errors(), '')

    def test_a_hit_makes_it_fly_back(self):
        g = self.road()
        k = g.know_track()
        self.lua.execute(f"car.x = {k['x0'] + 40} car.z = overlay(car.x, 0, 'road') + 0.3")
        self.settle()
        g.frames(150)
        before = g.chaserAt()
        self.assertIsNotNone(before)
        g.M.struck(1, 40000, 0, 0)  # the car kicked it: a light beach ball gives way
        g.frames(6)
        after = g.chaserAt()
        self.assertLess(after[0], before[0] - 1, 'it did not fly back')
        self.assertEqual(g.errors(), '')

    def test_a_jump_is_shown_and_counted(self):
        g = self.road()
        k = g.know_track()
        speed = k['info']['speed'] / 3.6 * 1.05
        # drives from the start line, as the game would
        x, z, vx, vz, flying, t = k['x0'] - 20, 0.55, speed, 0.0, False, 0.0
        step = 0.02
        while not flying or t < 8:
            x += vx * step
            if x < k['lip']:
                z = (g.overlay(x, 0, 'road') or 0) + 0.55
            else:
                if not flying:
                    flying, t = True, 0
                    vx, vz = speed * 0.9858, speed * 0.1676
                vz -= 9.81 * step
                z += vz * step
                floor = g.overlay(x, 0, 'road') or self.lua.eval(f'cliff({x}, 0)')
                if z < floor + 0.55 and x > k['lip'] + 1:
                    z, vz, vx = floor + 0.55, 0, vx * 0.99
            t += step
            g.car.x, g.car.y, g.car.z = x, 0, z
            g.car.speed = g.vec3(vx, 0, vz)
            g.M.onUpdate(step)
        jumps = list(g.jumps.values())
        self.assertTrue(jumps and jumps[0]['flying'], jumps)
        landed = [j for j in jumps if j['landed']]
        self.assertTrue(landed, jumps)
        self.assertGreater(landed[0]['metres'], 10)
        self.assertGreater(landed[0]['speed'], 60)
        self.assertEqual(g.errors(), '')

    def test_switching_off_leaves_the_map_as_it_was(self):
        g = self.road(build=False)
        before = g.snapshot()
        g.M.buildHere()
        self.settle()
        self.assertGreater(self.ours(g), 0)
        self.assertEqual(g.snapshot(), before)  # the map itself was not touched
        self.set('enabled', False)
        self.settle()
        self.assertEqual(self.ours(g), 0)
        self.assertEqual(g.snapshot(), before)
        self.assertEqual(g.errors(), '')

    def test_the_place_is_kept_for_the_next_level(self):
        g = self.road(level=1)
        first = self.info()
        self.set('level', 3)
        self.settle()
        second = self.info()
        self.assertEqual(second['gap'], 76)
        self.assertEqual(second['chaser'], 'boulder')
        self.assertNotEqual(first['run'], second['run'])
        places = g.files['settings/threeRoads.json'].places
        self.assertEqual(len(places[g.mission]), 5)
        self.assertGreater(self.ours(g), 0)
        self.assertEqual(g.errors(), '')

    def test_pressed_twice_builds_it_again(self):
        g = self.road()
        made = lambda: sorted(o.id for o in g.objects.values() if getattr(o, 'parts', None))
        first = made()
        g.M.buildHere()
        self.settle()
        second = made()
        self.assertNotEqual(first, second)
        self.assertEqual(len(first), len(second))
        self.assertIsNone(self.state().problem)
        # somewhere else: it starts there
        self.lua.execute('car.x, car.y = -60, 40 car.z = cliff(-60, 40)')
        g.M.buildHere()
        self.settle()
        self.assertIsNone(self.state().problem)
        self.assertEqual(list(g.teleported.values())[:2], [-60, 40])
        self.assertIsNone(g.overlay(-120, 0, 'road'))
        self.assertEqual(g.errors(), '')

    def test_a_hill_is_refused_without_harm(self):
        g = self.road(ground='function(x, y) return x > -40 and (x + 40) * 1.2 or 0.3 end', build=False)
        g.M.buildHere()
        self.settle()
        self.assertIsNotNone(self.state().problem)
        self.assertEqual(self.ours(g), 0)
        self.assertEqual(g.errors(), '')

    def test_car_back_to_the_start(self):
        g = self.road()
        k = g.know_track()
        self.lua.execute(f"car.x = {k['first'] + 50} car.z = overlay(car.x, 0, 'road') + 0.3")
        g.M.toStart()
        self.settle()
        self.assertIsNotNone(g.teleported)
        tx = list(g.teleported.values())
        self.assertLess(abs(tx[0] - k['x0']), 0.5)
        self.assertLess(abs(tx[1]), 0.5)
        self.assertGreater(tx[2], 0)
        self.assertEqual(g.errors(), '')

    def test_the_trees_come_back(self):
        g = self.road(build=False)
        self.lua.execute("""local f = byName.theForest
          for x = -160, 400, 12 do for y = -12, 12, 6 do
            f:createNewItem(levelFile[1][1], { p = vec3(x, y, 0) }, 1)
          end end
          function count(all)
            local n = 0
            for _, o in pairs(objects) do if o.class == 'Forest' then for _, i in pairs(o.items) do
              local p = i:getPosition()
              if all or (math.abs(p.y) < 7 and p.x > -130 and p.x < 300) then n = n + 1 end
            end end end
            return n
          end""")
        total, there = g.count(True), g.count()
        self.assertGreater(there, 50)
        g.M.buildHere()
        self.settle()
        self.assertEqual(g.count(), 0)
        self.set('enabled', False)
        self.settle()
        self.settle()
        self.assertEqual((g.count(True), g.count()), (total, there))
        self.assertEqual(g.errors(), '')

    def test_a_pause_is_left_alone(self):
        g = self.road()
        k = g.know_track()
        self.lua.execute(f"""car.x = {k['lip'] + 5} car.z = {k['info']['run'] and 'overlay(car.x, 0, "road") or 3'}
          car.speed = vec3(30, 0, 0) paused = true""")
        self.settle()
        before = g.chaserAt()
        g.frames(20)
        self.assertEqual(g.chaserAt(), before)
        self.assertEqual(len(list(g.jumps.values())), 0)
        self.assertEqual(g.errors(), '')

    def test_numpad_7_hides_the_panel(self):
        actions = json.loads((MOD / 'lua/ge/extensions/core/input/actions/threeRoads.json').read_text())
        keys = json.loads((MOD / 'settings/inputmaps/keyboard_threeRoads.json').read_text())
        self.assertEqual(keys, {'bindings': [{'control': 'numpad7', 'action': 'threeRoads_panel'}]})
        press = actions['threeRoads_panel']['onDown']
        self.start()
        g = self.lua.globals()
        g.M.requestState()
        self.assertFalse(self.state().hidden)
        self.lua.execute('extensions = extensions or {} extensions.threeRoads = M')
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
            local map = createObject('ActionMap', 'ThreeRoadsActionMap')
            function map:pushFirst() pushes = pushes + 1 end
            function map:pop() pops = pops + 1 end''')
        g.frames(400)
        self.assertEqual((g.pushes, g.pops), (1, 0))
        g.M.onSerialize()
        self.assertEqual((g.pushes, g.pops), (1, 1))
        self.assertEqual(g.errors(), '')

    def test_json_files(self):
        self.start()
        for path in MOD.rglob('*.json'):
            json.loads(path.read_text())
        for path in MOD.rglob('main.materials.json'):  # every picture a material names is there
            for name, material in json.loads(path.read_text()).items():
                self.assertEqual((material['name'], material['mapTo']), (name, name))
                for value in material['Stages'][0].values():
                    if isinstance(value, str) and value.startswith('/art/'):
                        self.assertTrue((MOD / value.lstrip('/')).is_file(), value)
        # the app: its files are there, and the directive of app.json is the one of app.js
        app = MOD / 'ui/modules/apps/ThreeRoads'
        meta = json.loads((app / 'app.json').read_text())
        self.assertEqual(meta['directive'], 'threeRoads')
        self.assertIn("directive('threeRoads'", (app / 'app.js').read_text())
        self.assertIn('<div class="three-roads"', (app / 'app.html').read_text())
        self.assertIn('ThreeRoadsState', (app / 'app.js').read_text())

    def test_the_pictures_are_there(self):
        for path in list((MOD / 'art/threeRoads').glob('*.png')) + \
                list((MOD / 'ui/modules/apps/ThreeRoads').glob('*.jpg')) + \
                list((MOD / 'ui/modules/apps/ThreeRoads').glob('*.png')):
            with Image.open(path) as img:
                self.assertGreater(img.width, 16, path.name)
                self.assertGreater(img.height, 16, path.name)


if __name__ == '__main__':
    unittest.main(verbosity=2)
