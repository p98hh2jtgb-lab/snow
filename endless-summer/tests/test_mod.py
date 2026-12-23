"""Runs the mod's Lua against a small fake of the engine: python3 tests/test_mod.py (needs lupa, pillow)."""
import json, math, random, re, unittest
from pathlib import Path
from lupa.luajit21 import LuaRuntime
from PIL import Image

MOD = Path(__file__).resolve().parent.parent / 'mod'
GROUND = 'dirt', 'mud', 'rock', 'crust', 'concrete', 'rust', 'log'  # what the car comes down on after the jump
Image.MAX_IMAGE_PIXELS = None

ENGINE = r'''
objects, byName, nextId, calls = {}, {}, 0, { rebuild = 0, materialReload = 0, collision = 0, newMaterial = 0, set = 0, search = 0 }
files, events, now = {}, {}, 0
os.clock = function() now = now + 1e-6 return now end
function frameTime() return 0.02 end
local O = {}
O.__index = O
function O:getField(k, i) return self.f[(i or 0) > 0 and k .. '#' .. i or k] or '' end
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
function ours(class, kind) local n = 0 for _, o in pairs(objects) do if o.class == class and (o.name or ''):find('^endlessSummer_' .. (kind or 'bridge')) then n = n + 1 end end return n end
-- Our highest face over a point that is one of these materials and shows from above
function overlay(x, y, ...)
  local best
  for _, o in pairs(objects) do
    for _, part in ipairs(o.parts or {}) do
      local wanted = false
      for _, m in ipairs({ ... }) do wanted = wanted or part.material == 'endlessSummer_bridge_' .. m or part.material == 'endlessSummer_jump_' .. m end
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
  grip = {}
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
      queueGameEngineLua = function(_, back) extensions = { endlessSummer = M } assert(loadstring(back))() end } }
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
  if path:find('endlessSummer/tracks') then for _, n in ipairs({ 'print', 'road' }) do createObject('Material', 'endlessSummer_track_' .. n, { version = '1.5' }) end end
  if path:find('endlessSummer/grass') then createObject('Material', 'endlessSummer_grass', { version = '1.5' }) end
  if path:find('jungle_rock_island/art/shapes/groundcover') then createObject('Material', 'plants_grasses_v2', { version = '1.5' }) end
end
function getMissionFilename() return mission or '' end
function log(level, tag, msg) events[#events + 1] = level .. ' ' .. msg end
function ui_message() end
VariableRegistry = { get = function(name, default) return name == '$fps::waitForGPU' and 61.4 or default end }
panels, jumps = {}, {}
guihooks = { trigger = function(name, data) if name == 'EndlessSummerState' then lastState = data elseif name == 'EndlessSummerJump' then jumps[#jumps + 1] = data elseif name == 'EndlessSummerPanel' then panels[#panels + 1] = data.hidden else lastTracks = data end end }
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
    if o and not o.loaded and not (o.name or ''):find('^endlessSummer') and o.name ~= 'plants_grasses_v2' then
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
    M.onPreRender(0.05)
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
      for _, i in pairs(o.items) do if (i.data.name:find('^endlessSummer') ~= nil) == ours then out[#out + 1] = i end end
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
      if o.f['material#0'] ~= 'endlessSummer_grass' then out[#out + 1] = o.f['layer#0'] end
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
        g.realFile = lambda path: self.table(json.loads((MOD / path[1:]).read_text())) if path.startswith(('/art/endlessSummer/autumn', '/art/endlessSummer/bridge', '/art/endlessSummer/jump')) else None
        g.hasJungle, g.jungleItems = jungle, JUNGLE_ITEMS
        plain = lambda t: {k: plain(v) for k, v in t.items()} if hasattr(t, 'items') else t
        def encode(t):
            t = plain(t)
            t['position'] = [t['position'][k] for k in (1, 2, 3)]
            return json.dumps(t)
        g.jsonEncode = encode
        g.jsonDecode = lambda text: self.lua.table_from(json.loads(text), recursive=True)
        g.package.path = str(MOD / 'lua/?.lua')
        self.source = (MOD / 'lua/ge/extensions/endlessSummer.lua').read_text()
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

    def coast(self, **start):
        """A map with the files of East Coast USA beside it, and autumn chosen"""
        g = self.start(**start)
        leaf = lambda name: {'class': 'Material', 'name': name, 'mapTo': name, 'persistentId': 'x', 'version': 1.5, 'alphaTest': True,
                             'Stages': [{'baseColorMap': f'/assets/{name}_b.color.png', 'baseColorFactor': [0.9, 0.9, 0.9, 1]}, {}, {}, {}]}
        g.files[COAST + 'main.materials.json'] = self.table({'trunk_and_bark': {**leaf('trunk_and_bark'), 'alphaTest': False}, 'theirs': leaf('theirs')})
        for kind, names in LEAVES.items():
            g.files[f'{COAST}trees_{kind}/main.materials.json'] = self.table({n: leaf(n) for n in names})
            for shape in COAST_SHAPES[kind]:
                self.shape(f'{COAST}trees_{kind}/tree_{kind}_{shape}.cdae', shape_bytes(names))
        self.lua.execute("createObject('Material', 'theirs', {})")  # the map has this one already
        self.set('season', 2)
        return g

    def shape(self, path, data):
        self.lua.execute('files["%s"] = "%s"' % (path, ''.join('\\%03d' % b for b in data)))

    def old(self):
        """What stands of the map's own, in all forests"""
        return sorted(i.data.name for i in self.g.forestItems(False).values())

    def steps(self):
        return [(x.label, x.off) for x in self.g.lastState.steps.values()]

    def load(self):
        self.lua.globals().M = self.lua.execute(self.source)
        self.lua.execute('M.onExtensionLoaded()')

    def set(self, key, value):
        self.g.M.set(key, value)

    lua = None  # a test of a car alone has no map

    def tearDown(self):
        self.assertEqual(self.lua and self.lua.globals().errors() or '', '')

    def test_on_then_off_restores_everything(self):
        g = self.start()
        before = g.snapshot()
        self.set('rocks', True)
        self.set('enabled', True)
        self.assertGreater(len(self.grow()), 500)
        self.assertNotEqual(g.snapshot(), before)
        self.assertIn('es_lush_b_1024', g.shown['desert_sand'])
        self.assertIn('es_moss_b_1024', g.shown['rock_cliff'])
        self.assertIn('es_lush_b_1024', g.shown['snow_deep'])
        self.assertEqual(g.shown['asphalt'], '/levels/x/asphalt.png')
        for track in ('dirt_road', 'dirt_loose'):
            self.assertIn('es_asphalt_b_1024', g.shown[track])
        self.assertEqual(g.terrainField('desert_sand', 'baseColorBaseTexSize'), '512')  # 256 m of 0.5 m squares
        self.assertEqual(g.coverLayers(), 'BeachSand desert_sand grass_dry snow_deep')
        self.assertEqual(g.byName['dry_bush'].f['baseColorFactor'], '0.6000 0.5000 0.4800 1.0000')
        self.assertEqual(g.byName['street_sign'].f['baseColorFactor'], '1 1 1 1')
        self.assertAlmostEqual(g.sky.cloud, 0.15)
        self.assertIsNone(g.lastState.error)
        self.set('enabled', False)
        self.settle()
        self.assertEqual(g.snapshot(), before)
        self.assertEqual(len(g.jungleItemsPlanted()), 0)

    def test_the_heavy_work_is_done_once(self):
        """0.2 rebuilt the terrain once per material and had two GroundCovers per layer: 1 FPS on the user's PC."""
        g = self.start()
        self.set('enabled', True)
        self.settle()
        self.assertEqual(g.calls.rebuild, 1)
        g.coverLayers()
        self.assertEqual(g.covers, 5)  # four with leafy plants, one with all the flowers
        flowers = g.byName['endlessSummer_cover_5'].f
        self.assertEqual(len({flowers[f'layer#{i}'] for i in range(8)}), 4)
        # all green ground uses the same textures, so the engine keeps one set
        for key in ('baseColorBaseTex', 'normalBaseTex', 'normalDetailTex'):
            self.assertEqual(len({g.terrainField(n, key) for n in ('desert_sand', 'grass_dry', 'snow_deep', 'BeachSand')}), 1, key)
        self.assertEqual(g.shown['rock_cliff'], '/levels/x/rock_cliff.png')
        self.set('beaches', False)  # switched off and on again within one frame
        self.settle()
        self.assertEqual(g.calls.rebuild, 2)

    def test_settings_of_an_older_version_are_dropped(self):
        g = self.start()
        g.files['settings/endlessSummer.json'] = self.lua.table_from({'enabled': True, 'grass': 3, 'jungle': 3, 'rocks': True})
        self.load()
        g.M.requestState()
        self.assertEqual((g.lastState.enabled, g.lastState.grass, g.lastState.rocks), (False, 1, False))
        self.set('grass', 2)
        self.load()
        g.M.requestState()
        self.assertEqual(g.lastState.grass, 2)

    def test_trees_that_do_not_go_get_no_palms(self):
        g = self.start(water=20)  # under water nothing else grows
        g.stubborn = True
        self.set('enabled', True)
        self.assertEqual(len(self.grow()), 0)
        self.assertEqual(g.lastState.counts.oldTrees, 0)
        g.stubborn = False

    def test_frame_rate_is_measured_after_every_part(self):
        g = self.start()
        self.set('enabled', True)
        self.settle()
        self.assertEqual(self.steps(), [(x, False) for x in ('Before', 'Green ground', 'Sky', 'Water', 'Ground plants', 'Old trees out', 'Palms', 'Green bushes', 'Tyre tracks')])
        self.assertEqual((g.lastState.steps[1].fps, g.lastState.steps[1].wait), (50, 61))
        self.assertEqual(g.lastState.version, json.loads((MOD / 'ui/modules/apps/EndlessSummer/app.json').read_text())['version'])
        g.jungleItemsPlanted()
        self.assertEqual(g.forests, 1)  # the map's own and no other
        self.set('sky', False)
        self.settle()
        self.assertEqual(self.steps(), [('Before', False)])
        g.M.report()

    def test_a_part_that_ruins_the_frame_rate_goes(self):
        g = self.start()
        # 1 FPS as soon as more than 100 palms stand
        self.lua.execute('function frameTime() return #jungleItemsPlanted() > 100 and 1 or 0.01 end')
        self.set('enabled', True)
        self.assertEqual(self.grow(), [])
        self.assertEqual(self.steps()[-5:-1], [('Old trees out', False), ('Palms', True), ('Without it', False), ('Green bushes', False)])
        self.assertFalse(g.lastState.needsReload)
        self.assertEqual(len(self.old()), 4)  # no bare map
        self.assertIn('es_lush', g.shown['desert_sand'])
        self.assertNotEqual(g.coverLayers(), '')
        self.set('sky', False)  # another setting does not bring them back
        self.assertEqual(self.grow(), [])
        self.set('jungle', 2)   # a click on theirs does
        self.settle()
        self.assertIn(('Palms', True), self.steps())
        self.set('guard', False)
        self.assertGreater(len(self.grow()), 100)

    def test_ground_plants_too_slow_and_damage_that_stays(self):
        g = self.start()
        self.lua.execute('hurt = false function frameTime() coverLayers() hurt = hurt or covers > 0 return hurt and 0.07 or 0.01 end')
        self.set('enabled', True)
        self.settle()
        self.assertIn(('Ground plants', True), self.steps())
        self.assertEqual(g.coverLayers(), '')
        self.assertTrue(g.lastState.needsReload)
        self.set('enabled', False)
        self.settle()
        self.assertEqual(self.steps(), [('Summer off', False)])
        self.assertTrue(g.lastState.needsReload)

    def test_a_slow_computer_keeps_everything(self):
        g = self.start()
        self.lua.execute('function frameTime() return 0.05 + #jungleItemsPlanted() * 1e-5 end')
        self.set('enabled', True)
        self.assertGreater(len(self.grow()), 500)
        self.assertNotIn(True, [off for _, off in self.steps()])

    def test_editor_save_while_the_old_trees_come_back(self):
        g = self.start()
        before = g.snapshot()
        self.set('enabled', True)
        self.grow()
        self.set('enabled', False)
        g.M.onEditorBeforeSaveLevel()
        g.render()
        self.assertEqual(len(self.old()), 4)
        self.settle()
        self.assertEqual(g.snapshot(), before)

    def test_jungle_keeps_clear_of_roads_houses_water_and_cars(self):
        g = self.start(water=-5)
        self.set('jungle', 3)
        self.set('enabled', True)
        items = self.grow()
        self.assertIsNone(g.lastState.error)
        for i in items:
            x, y = i.pos.x, i.pos.y
            self.assertGreater(abs(x + 450), 4)                     # the track across the desert
            self.assertFalse(0 <= x < 20 and 0 <= y < 20)           # the building
            self.assertGreater((x + 400) ** 2 + (y - 100) ** 2, 64)  # the car
            self.assertFalse(-256 <= x < 0, 'asphalt or dirt road')
            self.assertLess(x, 384)                                 # the steep track
            self.assertLess(abs(i.pos.z - 10), 3)
        self.assertEqual({i.data.f['collidable'] for i in items}, {'0', '1'})
        spots = [(round(i.pos.x, 3), round(i.pos.y, 3)) for i in items]
        self.set('enabled', False)
        self.set('enabled', True)
        self.assertEqual(sorted(spots), sorted((round(i.pos.x, 3), round(i.pos.y, 3)) for i in self.grow()))
        # under the sea nothing grows, only the map's own trees are swapped
        g = self.start(water=20)
        self.set('enabled', True)
        self.assertLessEqual(len(self.grow()), 2)

    def test_old_trees_give_way_only_when_asked(self):
        g = self.start()
        self.set('enabled', True)
        self.grow()
        self.assertEqual(self.old(), ['objects/streetlight', 'rocks/utah_rock_1'])
        self.set('swapTrees', False)
        self.grow()
        self.assertEqual(len(self.old()), 4)
        self.set('jungle', 0)
        self.settle()
        self.assertEqual(len(g.jungleItemsPlanted()), 0)

    def test_trees_can_go_while_the_palms_stand(self):
        g = self.start()
        self.set('swapTrees', False)
        self.set('enabled', True)
        self.assertGreater(len(self.grow()), 500)
        self.assertEqual(len(self.old()), 4)
        self.set('swapTrees', True)
        self.assertGreater(len(self.grow()), 500)
        self.assertEqual(self.old(), ['objects/streetlight', 'rocks/utah_rock_1'])
        self.assertEqual(g.lastState.counts.oldTrees, 2)
        self.assertEqual(len(g.lastState.left), 0)

    def test_a_map_without_a_forest(self):
        g = self.start()
        self.lua.execute("byName.theForest.items = {} byName.theForest:delete()")
        self.set('enabled', True)
        self.assertGreater(len(self.grow()), 500)
        self.assertEqual(self.old(), [])  # the new Forest is emptied first
        self.assertEqual(g.forests, 1)
        self.set('enabled', False)
        self.settle()
        self.assertEqual(self.old() + self.grow(), [])
        self.assertEqual(g.forests, 1)  # deleting it can hang the game

    def shapes(self, **shapes):
        """Adds things to the map: name = (path, fields, height, how many)"""
        for name, (path, fields, height, count) in shapes.items():
            data = self.g.createObject('TSForestItemData', name, self.lua.table_from({'shapeFile': path, **fields}))
            data.high = height
            for i in range(count):
                self.lua.globals().spot = self.lua.eval('function(x, y) return { p = vec3(x, y, 10) } end')(-480 + i * 12, 340 + height)
                item = self.g.byName['theForest'].createNewItem(self.g.byName['theForest'], data, self.g.spot, 1)

    def standing(self):
        return sorted(set(self.old()))

    def test_every_kind_of_old_tree_goes(self):
        g = self.start()
        wind = {'trunkBendScale': '0.04', 'branchAmp': '0.1'}
        self.shapes(fir=('/levels/Utah/art/shapes/vegetation/fir_large_a.dae', {}, 24, 3),
                    douglas_a=('/assets/meshes/foliage/big_a.dae', {}, 20, 3),
                    noname=('/assets/meshes/foliage/large_07.dae', wind, 20, 3),
                    lowplant=('/assets/meshes/foliage/large_08.dae', wind, 1, 3),
                    lodgepole=('/levels/x/art/shapes/veg/lodgepole_1.dae', {}, 18, 3),
                    dead=('/levels/x/art/shapes/trees/trees_dead/dead_tree_2.dae', {}, 9, 3),
                    fence=('/levels/x/art/shapes/trees/fence_a.dae', {}, 2, 3),
                    firewatch=('/levels/x/art/shapes/bld/firewatch.dae', {}, 15, 3),
                    palm=('/levels/x/art/shapes/trees/palm_9.dae', wind, 15, 3))
        before = g.snapshot()
        self.set('enabled', True)
        self.grow()
        self.assertEqual(self.standing(), ['fence', 'firewatch', 'objects/streetlight', 'palm', 'rocks/utah_rock_1'])
        self.assertEqual([(t.name, t.count) for t in g.lastState.left.values()], [('firewatch', 3)])
        self.set('enabled', False)
        self.settle()
        self.assertEqual(g.snapshot(), before)

    def test_a_tree_that_stays_is_not_doubled(self):
        g = self.start()
        self.shapes(fir=('/levels/Utah/art/shapes/trees/fir.dae', {}, 24, 5))
        for i in list(g.byName['theForest']['items'].values()):
            if i.data.name == 'fir' and i.pos.x < -460: i.stuck = True
        before = g.snapshot()
        self.set('enabled', True)
        self.grow()
        self.assertEqual((g.lastState.counts.oldTrees, g.lastState.left[1].name, g.lastState.left[1].count), (5, 'stuck', 2))
        self.set('enabled', False)
        self.settle()
        self.assertEqual(g.snapshot(), before)

    def test_trees_that_are_single_objects_are_hidden(self):
        g = self.start()
        for name, shape, wide in (('a', 'trees/pine_a', 6), ('b', 'trees/treeline', 300), ('c', 'buildings/barn', 9)):
            o = g.createObject('TSStatic', name, self.lua.table_from({'shapeName': f'/levels/x/art/shapes/{shape}.dae', 'collisionType': 'Collision Mesh'}))
            o.pos = g.vec3(-300, 0, 10)
            o.box = self.lua.table_from({'minExtents': g.vec3(-300, 0, 10), 'maxExtents': g.vec3(-300 + wide, 6, 30)})
        before = g.snapshot()
        self.set('enabled', True)
        self.grow()
        f = lambda n: (g.byName[n].f['hidden'], g.byName[n].f['collisionType'])
        self.assertEqual((f('a'), f('b')[1], f('c')[1]), (('1', 'None'), 'Collision Mesh', 'Collision Mesh'))
        self.set('enabled', False)
        self.settle()
        self.assertEqual(g.snapshot(), before)

    def test_green_ground_feels_like_grass(self):
        g = self.start()
        g.be.reloadCollision()
        before = dict(g.grip)
        self.set('jungle', 0)  # the palms make the physics look again as well
        self.set('enabled', True)
        self.settle()
        grip = dict(g.grip)
        for name in ('desert_sand', 'grass_dry', 'snow_deep', 'BeachSand'):
            self.assertEqual(grip[name], 'GRASS')
        for name in ('asphalt', 'rock_cliff'):
            self.assertEqual(grip[name], before[name])
        self.set('enabled', False)
        self.settle()
        self.assertEqual(dict(g.grip), before)

    def car(self, x, y, meadow=False):
        g = self.start()
        if meadow:  # green everywhere, no dirt track
            self.lua.execute("getmetatable(byName.theTerrain).__index.getMaterialIdxWs = function() return 0 end byName.track2:setField('drivability', 0, '-1')")
        g.newCar(x, y)
        self.set('jungle', 0)
        self.set('enabled', True)
        self.settle()
        self.assertEqual(len(g.tracks()), 0)  # a parked car draws nothing
        return g

    def test_tyres_leave_tracks_on_green_ground_only(self):
        g = self.car(-500, 0)
        g.drive(0, 0.5, 120)  # 60 m over the green sand
        self.assertEqual({round(d.x, 2) for d in g.tracks().values()}, {-500.8, -499.2})
        self.assertEqual({round(d.uy, 3) for d in g.tracks().values()}, {1})  # the tread points the same way in both kinds
        self.assertTrue(all(g.off(x, y / 10) < 0.01 for x in (-500.8, -499.2) for y in range(5, 610)))  # no holes
        self.assertLess(g.decalsMade, 2 * 63 / 0.22 + 5)  # the rear wheels roll in the track of the front ones
        n = g.decalsMade
        g.car.high = 3  # a jump
        g.drive(0, 0.5, 40)
        self.assertEqual(g.decalsMade, n)
        g.car.high = 0
        g.drive(0.5, 0, 160)  # across the dirt track at x = -450 to x = -420
        xs = [d.x for d in g.tracks().values()]
        self.assertGreater(max(xs), -425)
        self.assertFalse([x for x in xs if abs(x + 450) < 3.5])
        g.car.x = -200  # asphalt
        n = g.decalsMade
        g.drive(0, 0.5, 60)
        self.assertEqual(g.decalsMade, n)
        self.set('tracks', False)
        self.assertEqual(len(g.tracks()), 0)
        self.assertEqual((g.live(), g.ourRoads()), (0, 0))

    def test_tracks_reach_the_wheels_in_every_picture(self):
        g = self.car(-500, 0)
        # slow, askew, 72 km/h, 290 km/h, back in its own track, creeping
        for dx, dy in ((0, 0.05), (0.003, 0.05), (0, 0.4), (0, 1.6), (0, -0.05), (0, 0.011)):
            g.drive(dx, dy, 30)
            for _ in range(100):
                g.drive(dx, dy, 1)
                self.assertLess(g.gap(), 0.112)  # the end lies under the tyre, half a print from its middle at most
        for high in (-0.25, 0.05, 0.1):  # the springs and tyres give, the track goes on
            g.car.high = high
            g.drive(0, 0.05, 40)
            self.assertLess(g.gap(), 0.112)
        n = g.decalsMade
        g.drive(0, 0, 50)  # standing still costs nothing
        self.assertEqual(g.decalsMade, n)

    def test_a_wheel_between_two_prints_does_not_hang_the_game(self):
        g = self.car(-500, 0)
        for step in (0.011, 0.022, 0.055, 0.11, 0.22):
            g.drive(0, step, 100)
            self.assertLess(g.decalsMade, 4000)

    def test_tracks_in_curves(self):
        g = self.car(0, 0, meadow=True)
        for speed, curve in ((0.3, 0), (0.3, 1 / 12), (0.3, -1 / 6), (0.1, 1 / 5), (0.6, 1 / 15)):
            for i in range(60):
                g.steer(speed, curve, 1)
                if curve or i > 5:
                    self.assertLess(g.gap(), 0.15)
        self.assertLess(g.bare(1000), 0.15)

    def test_tracks_stay_whole_and_cheap_while_they_become_roads(self):
        g = self.car(0, 0, meadow=True)
        lap = [(0.5, 0, 60), (0.5, 1 / 10, 63), (0.3, 0, 30), (0.5, -1 / 8, 50), (1.4, 0, 60), (0.5, 1 / 10, 63), (1, 0, 120), (0.2, 1 / 6, 50)]
        way = 0
        for speed, curve, n in lap * 3:
            for i in range(n):
                g.steer(speed, curve, 1)
                way += speed
                self.assertLessEqual(g.live(), 800)
                if i % 7 == 0:
                    self.assertLess(g.bare(1200), 0.15)  # in no picture is there a hole
        self.assertGreater(way, 900)
        self.assertLess(g.live(), 800)
        self.assertLess(g.ourRoads() / way, 0.45)  # a few per 10 m, not one per bit of curve
        n = g.live()
        g.steer(0, 0, 100)
        self.assertLessEqual(g.live(), n)

    def test_driving_does_no_slow_work(self):
        """0.7 and 0.8 set the material of the decals again for every print: 3.6 ms per frame on the user's PC."""
        g = self.car(0, 0, meadow=True)
        g.drive(0, 0.5, 5)
        before = (g.calls.newMaterial, g.calls.set, g.calls.search, g.calls.materialReload, g.calls.collision, g.calls.rebuild)
        g.steer(0.5, 0, 200)
        g.steer(0.5, 0.1, 200)
        self.assertGreater(g.roadsMade, 20)
        self.assertEqual((g.calls.newMaterial, g.calls.set, g.calls.search, g.calls.materialReload, g.calls.collision, g.calls.rebuild), before)
        self.set('tracks', False)
        self.set('tracks', True)
        self.settle()
        g.steer(0.5, 0, 50)
        self.assertGreater(g.live(), 0)
        self.assertEqual(g.calls.newMaterial, before[0] + 1)

    def test_donuts_do_not_fill_the_place_with_prints(self):
        g = self.car(0, 0, meadow=True)
        for i in range(900):
            g.steer(0.4, 1 / 5 + 0.03 * math.sin(i / 60), 1)
            self.assertLessEqual(g.live(), 800)
        self.assertLess(g.bare(2000), 0.15)

    def test_on_foot_the_last_tracks_become_roads_too(self):
        g = self.car(0, 0, meadow=True)
        g.drive(0, 0.5, 100)
        self.lua.execute("function car:getJBeamFilename() return 'unicycle' end")
        g.drive(0, 0.5, 21)  # it looks once in a second
        n = g.decalsMade
        g.drive(0, 0.5, 100)
        self.assertEqual((g.decalsMade, g.live()), (n, 0))
        self.assertLess(max(g.off(x, y / 10) for x in (-0.8, 0.8) for y in range(0, 510)), 0.15)

    def test_another_car_takes_over(self):
        g = self.car(-500, 0)
        g.drive(0, 0.5, 60)
        self.lua.execute('newCar(-480, 0) function car:getId() return 88888 end')
        g.drive(0, 0.5, 400)
        self.assertLess(g.live(), 400)
        self.assertLess(g.bare(5000), 0.15)

    def test_tracks_lie_on_a_slope(self):
        g = self.car(-500, 0)
        self.lua.execute("local O = getmetatable(byName.theTerrain).__index function O:getHeight(p) return 10 + 0.5 * (p.y - 1.3) end")
        self.lua.execute("function car:getNodePosition(n) local x = ({ -0.9, -0.7, 0.9, 0.7 })[n % 4 + 1] return vec3(x, 0, 0.35 * 1.118 - 0.65) end")
        for _ in range(100):
            self.lua.execute('car.z = car.z + 0.1')
            g.drive(0, 0.2, 1)
        ds = list(g.tracks().values())
        self.assertGreater(len(ds), 30)
        for d in ds:
            self.assertAlmostEqual(d.z, 10 + 0.5 * (d.y - 1.3), 5)
            if not d.road:
                self.assertAlmostEqual(d.up.y / d.up.z, -0.5, 5)

    def test_the_oldest_tracks_go(self):
        g = self.car(-500, -400)
        for i in range(12):
            g.drive(0, 1.6 if i % 2 == 0 else -1.6, 460)
            g.drive(1.6, 0, 3)
            self.assertLessEqual(g.ourRoads(), 1000)
            if i == 1:
                first = min(d.x for d in g.tracks().values())
        self.assertGreater(g.roadsMade, 1100)
        self.assertEqual(g.ourRoads(), 1000)
        self.assertGreater(min(d.x for d in g.tracks().values()), first)
        g.M.onClientEndMission()
        self.assertEqual((g.live(), g.ourRoads()), (0, 0))

    def test_decals_of_others_stay(self):
        g = self.car(-500, 0)
        g.drive(0, 0.5, 60)
        # the engine threw ours away and gave the numbers to decals of the map
        self.lua.execute("for id in pairs(decals) do decals[id] = { id = id, template = { getName = function() return 'crossing_white' end } } end")
        n = g.live()
        self.set('enabled', False)
        self.assertEqual((g.live(), g.ourRoads()), (n, 0))

    def test_game_without_the_jungle_map(self):
        g = self.start(jungle=False)
        before = g.snapshot()
        self.set('enabled', True)
        self.grow()
        self.assertIn('Jungle Rock Island', g.lastState.error)
        self.assertEqual(g.byName['endlessSummer_cover_1'].f['material#0'], 'endlessSummer_grass')
        self.assertIn('es_lush', g.shown['desert_sand'])
        self.set('enabled', False)
        self.settle()
        self.assertEqual(g.snapshot(), before)
        g.events = self.lua.table()

    def test_leafy_ground_copies_the_jungle_maps_plants(self):
        g = self.start()
        self.set('enabled', True)
        self.settle()
        f = g.byName['endlessSummer_cover_1'].f
        self.assertEqual(f['material#0'], 'plants_grasses_v2')
        self.assertEqual(f['billboardUVs#0'], '0 0.75 0.25 0.25')
        self.assertEqual(f['billboardUVs#7'], '0.5 0.5 0.5 0.5')
        self.assertIsNone(f['billboardUVs#8'])
        self.assertAlmostEqual(float(f['probability#2']), 0.15)

    def test_material_names(self):
        self.start()
        classify = lambda *a: self.g.M.classify(*a)
        self.assertEqual(classify('rocky_dirt', 'DIRT_ROCKY', False, False), 'lush')
        self.assertEqual(classify('Sandstone', 'ROCK', False, True), 'moss')
        self.assertIsNone(classify('Sandstone', 'ROCK', False, False))
        # gravel is a road only where roads are, everything mostly under roads is one, a railway and old asphalt are not
        for want, *a in ((None, 'gravel', 'GRAVEL'), ('road', 'gravel', 'GRAVEL', 0.2), ('road', 'dirt_gravel', 'GRAVEL'), ('road', 'Dirt', 'GRAVEL'),
                         ('road', 'trail', 'DIRT'), ('road', 'dirt_road', ''), (None, 'railway_track', 'GRAVEL'), (None, 'old_road', 'ASPHALT_OLD'),
                         ('lush', 'dirt_loose', 'DIRT_LOOSE', 0.3), ('road', 'dirt_loose', 'DIRT_LOOSE', 0.31), ('lush', 'dirt_grass', 'DIRT', 2),
                         (None, 'Rock', 'ROCK', 0.9), (None, 'asphalt_dirt', 'DIRT', 0.9), ('road', 'brown_01', 'DIRT', 0.5), (None, 'BeachSand', 'SAND', 0.9)):
            self.assertEqual(classify(a[0], a[1], True, False, *a[2:]), want, a)
        self.assertIsNone(classify('Rock', 'ROCK', False, True, 0.9))
        for name in ('dirt_tiretracks', 'Dirt_road_variation_03', 'm_mud_large', 'trail_01', 'dirt_road_gravels'):
            self.assertTrue(self.g.M.isDirt(name), name)
        for name in ('utah_asphalt_road_dirt_edge', 'm_line_white', 'm_mud_water', 'railway_gravel', 'endlessSummer_track_road', 'road_invisible', ''):
            self.assertFalse(self.g.M.isDirt(name), name)

    def test_water(self):
        g = self.start(water=-5)
        before = g.snapshot()
        self.set('enabled', True)
        self.assertFalse([p for p in self.grow() if p.pos.x < -300 and abs(p.pos.y - 400) < 20])  # no palms in the river
        river, fall, sea = (g.byName[n] for n in ('theRiver', 'theFall', 'sea'))
        self.assertEqual(g.lastState.counts.water, 2)
        rebuilds = g.calls.rebuild
        for n, look in enumerate(('lagoon', 'blue', 'green'), 1):
            self.set('water', n)
            self.settle()
            for w in (river, sea):
                self.assertEqual(w.strip, f'/art/endlessSummer/water/es_water_{look}_b.color.png')  # the picture on screen
                with Image.open(MOD / w.strip.lstrip('/')) as img:
                    self.assertEqual((img.size, img.mode), ((256, 16), 'RGB'))
            self.assertEqual((river.f['baseColor'], river.f['depthGradientMax'], river.f['reflectivity'], river.f['flowMagnitudePhysics']), ('255 255 255 255', '15', '0.35', '2.75'))
            self.assertEqual(fall.f['baseColor'], '248 208 169 255')
        self.assertEqual(g.calls.rebuild, rebuilds)  # the ground has nothing to do with it
        self.set('water', 4)
        self.settle()
        self.assertEqual(g.lastState.counts.water, 3)
        for w in (river, sea, fall):  # no white waterfall above lava
            self.assertEqual((w.strip, w.f['foamTex']), ('/art/endlessSummer/water/es_water_lava_b.color.png', '/art/endlessSummer/water/es_lava_b.color.png'))
            self.assertTrue((MOD / w.strip.lstrip('/')).is_file())
        with Image.open(MOD / river.f['foamTex'].lstrip('/')) as img:
            self.assertEqual((img.size, img.mode), ((512, 512), 'RGBA'))
        self.assertEqual((river.f['emissive'], river.f['rippleSpeed'], river.f['rippleSpeed#1'], river.f['rippleSpeed#2']), ('1', '-0.04', '0.02', '0.008'))
        self.assertIsNone(sea.f['emissive'])  # a field the game does not tell could not be put back
        self.assertEqual(list(g.toCars.values()), ['extensions.load("endlessSummer_lava") endlessSummer_lava.water = true'])
        self.set('water', 0)
        self.assertEqual(list(g.toCars.values())[1:], ['extensions.unload("endlessSummer_lava")'])
        self.assertEqual((river.strip, river.f['waterFogDensity'], g.lastState.counts.water), ('/levels/Utah/art/water/depthcolor_ramp.png', '2', 0))
        self.set('water', 2)
        self.settle()
        g.M.onEditorBeforeSaveLevel()
        self.assertEqual(river.f['baseColor'], '248 208 169 255')
        g.M.onEditorAfterSaveLevel()
        self.settle()
        self.assertIn('es_water_blue', river.strip)
        self.set('enabled', False)
        self.settle()
        self.assertEqual(g.snapshot(), before)

    def test_dirt_roads(self):
        g = self.start()
        g.be.reloadCollision()
        grip = dict(g.grip)
        self.set('jungle', 0)
        self.set('enabled', True)
        self.settle()
        self.assertEqual(g.calls.rebuild, 1)
        self.assertEqual((g.lastState.counts.terrain, g.lastState.counts.roads, g.lastState.counts.decals), (4, 2, 3))
        self.assertEqual((set(g.lastState.grounds.roads.split(', ')), g.lastState.grounds.alone), ({'dirt_road', 'dirt_loose'}, 'rock_cliff, asphalt'))
        m = lambda name, key: g.byName[name].f[key]
        for n, (look, model) in enumerate((('asphalt', 'ASPHALT'), ('gravel', 'GRAVEL'), ('soil', None)), 1):
            self.set('roads', n)
            self.settle()
            self.assertEqual(g.calls.rebuild, n)  # one for every change
            for name in ('dirt_road', 'dirt_loose'):
                self.assertIn(f'es_{look}_b_1024', g.shown[name])
                self.assertIn('es_stone_nm_1024', g.terrainField(name, 'normalDetailTex'))
                self.assertEqual(g.grip[name], model or grip[name])
            self.assertEqual(len({g.terrainField(n, 'normalBaseTex') for n in ('dirt_road', 'dirt_loose')}), 1)  # one set of textures
            self.assertEqual(g.terrainField('dirt_road', 'normalMacroStrength') == '0.1 0.1', n == 1)
            image = m('m_dirt_tiretracks', 'baseColorMap')
            self.assertEqual(image, f'/art/endlessSummer/roads/es_road_{look}_b.color.png')
            self.assertTrue((MOD / image.lstrip('/')).is_file())
            self.assertEqual((m('m_dirt_tiretracks', 'opacityMap'), m('m_dirt_tiretracks', 'baseColorFactor')), ('/levels/x/o.png', '1 1 1 1'))
            self.assertEqual(m('m_dirt_tiretracks', 'normalMapStrength'), '0.3' if n == 1 else '1.5')
            self.assertEqual(m('dirt_old', 'colorMap'), '/levels/x/old.dds')
            self.assertNotEqual(m('dirt_old', 'diffuseColor'), '0.9 0.9 0.9 1')
            for name in ('utah_asphalt_road_dirt_edge', 'm_line_white'):
                self.assertEqual(m(name, 'baseColorMap'), '/levels/x/b.png')
        # nothing grows on them, and no plants are planted by accident
        self.assertEqual(g.coverLayers(), 'BeachSand desert_sand grass_dry snow_deep')
        self.set('roads', 0)
        self.settle()
        for name in ('dirt_road', 'dirt_loose'):
            self.assertEqual((g.shown[name], g.grip[name]), (f'/levels/x/{name}.png', grip[name]))
        self.assertEqual(m('m_dirt_tiretracks', 'baseColorMap'), '/levels/x/b.png')
        self.set('roads', 2)
        g.frames(2)
        g.M.onClientEndMission()
        self.assertEqual((m('m_dirt_tiretracks', 'baseColorMap'), m('dirt_old', 'diffuseColor')), ('/levels/x/b.png', '0.9 0.9 0.9 1'))
        g = self.start()
        before = g.snapshot()
        g.M.set('roads', 3)
        self.set('enabled', True)
        for p in self.grow():  # no palms on the roads
            self.assertNotIn(math.floor((p.pos.x + 512) / 128), (3, 7))
        self.set('enabled', False)
        self.settle()
        self.assertEqual(g.snapshot(), before)

    def test_quick_off_on_off_keeps_the_originals(self):
        g = self.start()
        before = g.snapshot()
        for on, frames in ((True, 14), (False, 3), (True, 200), (False, 1), (True, 420), (False, 2), (True, 520), (False, 0), (True, 3), (False, 0)):
            self.set('enabled', on)
            g.frames(frames)  # switched off again half way
        self.settle()
        self.assertEqual(g.snapshot(), before)

    def test_cars_that_come_later_know_the_lava(self):
        g = self.start()
        g.objects[901] = self.lua.execute('told901 = {} return { queueLuaCommand = function(_, text) told901[#told901 + 1] = text end }')
        g.M.onVehicleSpawned(901)
        self.set('water', 4)
        self.set('enabled', True)
        self.settle()
        self.assertEqual(len(g.told901), 0)
        g.M.onVehicleSpawned(901)
        self.assertEqual(list(g.told901.values()), ['extensions.load("endlessSummer_lava") endlessSummer_lava.water = true'])
        self.assertTrue((MOD / 'lua/vehicle/extensions/endlessSummer/lava.lua').is_file())  # where the game looks for that name
        g.objects[901] = None
        self.set('water', 9)
        self.assertEqual(g.lastState.water, 4)
        self.set('roads', 9)
        self.assertEqual(g.lastState.roads, 3)
        self.set('water', 1)
        self.settle()
        self.assertEqual(g.toCars[2], 'extensions.unload("endlessSummer_lava")')

    def lava_car(self, walking=False, burns=True):
        """The Lua of one car with 400 parts, with the lava part loaded"""
        lua = LuaRuntime()
        lua.execute(CAR)
        g = lua.globals()
        g.walking = walking
        if not burns:
            g.fire.updateGFX = g.nop
        g.lava = lua.execute((MOD / 'lua/vehicle/extensions/endlessSummer/lava.lua').read_text())
        g.lava.onExtensionLoaded()
        return g

    def test_car_explodes_in_lava(self):
        g = self.lava_car()
        g.drive(300)
        self.assertEqual((g.blasts, g.bangs, g.broken), (0, 0, 0))
        self.assertGreater(g.asked, 400)
        self.assertLessEqual(g.asked, 300 * 16)  # not every part in every frame
        g.surface = 0.05  # only the tyres are wet
        g.drive(25)
        self.assertEqual((g.blasts, g.bangs, g.broken, g.sound), (1, 1, 1, 1))
        self.assertLess(g.center.z, g.high - 1)  # from below
        self.assertLess(g.center.mass, 0)  # away from there
        self.assertTrue(g.burning)  # though it lies in what is water for the game
        g.drive(200)
        self.assertEqual((g.blasts, g.bangs), (1, 1))  # once
        self.assertTrue(g.burning)
        g.surface = -9
        g.lava.onReset()
        g.drive(100)
        self.assertEqual(g.blasts, 1)
        g.surface = 1
        g.fire.updateGFX()
        self.assertFalse(g.burning)  # the fire is the game's own again
        g.lava.onReset()
        g.drive(15)
        self.assertEqual(g.blasts, 1)  # some time to get away
        g.drive(60)
        self.assertEqual((g.blasts, g.burning), (2, True))
        g.lava.onExtensionUnloaded()
        g.fire.updateGFX()
        self.assertFalse(g.burning)
        self.assertEqual(g.warnings, 0)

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

    def test_lava_and_people_on_foot_or_things_without_fuel(self):
        g = self.lava_car(walking=True)
        g.surface = 1
        g.drive(100)
        self.assertEqual((g.blasts, g.asked), (0, 0))
        g = self.lava_car(burns=False)
        g.surface = 1
        g.beamstate.breakAllBreakgroups = None
        g.fire.explodeVehicle = g.failing
        g.drive(100)
        self.assertEqual((g.blasts, g.sound, g.warnings), (1, 1, 1))  # one thing that fails does not stop the others

    def test_beach_stays_sandy_only_with_water(self):
        g = self.start(water=-5)
        self.set('enabled', True)
        self.settle()
        self.assertEqual(g.shown['BeachSand'], '/levels/x/BeachSand.png')
        self.assertEqual(g.byName['m_sand_tiretracks'].f['baseColorMap'], '/levels/x/b.png')
        self.set('beaches', False)
        self.settle()
        self.assertIn('es_road_asphalt', g.byName['m_sand_tiretracks'].f['baseColorMap'])
        self.assertIn('es_lush', g.shown['BeachSand'])

    def test_changing_one_setting_leaves_the_rest_alone(self):
        g = self.start()
        self.set('enabled', True)
        self.settle()
        updates = g.calls.rebuild
        self.set('grass', 3)
        self.set('sky', False)
        self.settle()
        self.assertEqual(g.calls.rebuild, updates)
        self.assertAlmostEqual(g.sky.cloud, 0.6)
        self.set('grass', 0)
        self.settle()
        self.assertEqual(g.coverLayers(), '')

    def test_players_own_sky_is_kept(self):
        g = self.start()
        self.set('enabled', True)
        self.settle()
        self.assertAlmostEqual(g.sky.cloud, 0.15)
        g.sky.cloud = 0.9
        self.set('enabled', False)
        self.assertAlmostEqual(g.sky.cloud, 0.9)
        self.assertAlmostEqual(g.sky.fog, 0.0002)

    def test_lua_reload_and_editor_save(self):
        g = self.start()
        before = g.snapshot()
        self.set('enabled', True)
        self.grow()
        saved = lambda: re.sub(r'(?m)^\w+ shows .*\n', '', g.snapshot())  # what is in the objects, not on the screen
        content = lambda: sorted(re.sub(r'(?m)^\d+ ', '', g.snapshot()).splitlines())
        summer = content()
        g.M.onEditorBeforeSaveLevel()
        self.assertNotIn('endlessSummer', saved())
        self.assertIn('trees/trees_conifer/tree_pine_a stands', saved())
        g.M.onEditorAfterSaveLevel()
        g.frames(40)
        self.grow()
        self.assertEqual(content(), summer)
        g.M.onSerialize()
        self.assertNotIn('endlessSummer', saved())
        self.load()
        g.frames(40)
        self.grow()
        self.set('enabled', False)
        self.settle()
        self.assertEqual(g.snapshot(), before)

    def test_autumn_on_then_off_restores_everything(self):
        g = self.coast()
        before = g.snapshot()
        self.set('rocks', True)
        self.set('enabled', True)
        trees = self.grow()
        self.assertGreater(len(trees), 500)
        self.assertIsNone(g.lastState.error)
        self.assertEqual(self.steps(), [(x, False) for x in ('Before', 'Golden ground', 'Sky', 'Water', 'Ground plants', 'Old trees out',
                                                             'Autumn trees', 'Golden bushes', 'Tyre tracks', 'Falling leaves')])
        for ground in ('desert_sand', 'rock_cliff', 'snow_deep'):
            self.assertIn('es_fall_b_1024', g.shown[ground])
        self.assertIn('es_leaves_b_1024', g.terrainField('desert_sand', 'baseColorDetailTex'))
        self.assertNotIn('es_leaves', g.terrainField('rock_cliff', 'baseColorDetailTex') or '')  # still rock under it
        self.assertIn('es_asphalt_b_1024', g.shown['dirt_road'])
        self.assertEqual(g.terrainField('desert_sand', 'groundmodelName'), 'GRASS')
        # ground plants from the autumn atlas, each cell of it in use
        covers = [o.f for o in g.objects.values() if getattr(o, 'class') == 'GroundCover']
        self.assertEqual({f['material#0'] for f in covers}, {'endlessSummer_autumn_plants'})
        self.assertEqual({f[f'billboardUVs#{i}'] for f in covers for i in range(8)} - {None},
                         {f'{x} {y} 0.25 0.5' for x in ('0', '0.25', '0.5', '0.75') for y in ('0', '0.5')})
        self.assertEqual(g.byName['dry_bush'].f['baseColorFactor'], '1.2500 0.5000 0.5500 1.0000')
        self.assertEqual((g.sky.cloud, g.sky.fog, g.sky.cirrus), (0.42, 0.00045, 0.4))
        self.assertAlmostEqual(g.sky.time, 0.195)
        leaves = [o for o in g.objects.values() if getattr(o, 'class') == 'Precipitation']
        self.assertEqual(len(leaves), 2)
        for o in leaves:
            data = g.byName[o.f['dataBlock']]
            self.assertEqual(data.f['dropsPerSide'], '4')
            with Image.open(MOD / data.f['dropTexture'].lstrip('/')) as img:
                self.assertEqual((img.mode, img.width % 4, img.width), ('RGBA', 0, img.height))
            self.assertEqual((o.f['doCollision'], o.canSave), ('0', False))
        g.M.report()
        self.set('enabled', False)
        self.settle()
        self.assertEqual(g.snapshot(), before)
        self.assertEqual(self.steps(), [('Autumn off', False)])

    def test_autumn_trees_are_yellow_near_and_far(self):
        """The far picture of a tree comes from its shape, so each shape names leaves of ours. The game's own stay green."""
        g = self.coast()
        g.stall = 1.5  # the first tree of each shape takes long, that is no reason to give up
        self.set('enabled', True)
        shapes = {i.data.f['shapeFile'] for i in self.grow()}
        self.assertNotIn(True, [off for _, off in self.steps()])
        self.assertEqual(len(shapes), 10)
        yellow = 0
        for path in shapes:
            kind, shape = re.search(r'/tree_([a-z]+)_(\w+)_[a-z]+\.cdae$', path).groups()
            names = re.findall(r'es[a-z]\w+', self.lua.eval("files['%s']:gsub('[\\128-\\255]', ' ')" % path)[0])
            self.assertEqual(len(names), len(LEAVES[kind]))
            for old, new in zip(LEAVES[kind], names):
                self.assertEqual((len(new), new[3:]), (len(old), old[3:]))
                f = g.byName[new].f
                red, green, blue, _ = map(float, f['baseColorFactor'].split())
                self.assertTrue(red > 1.4 * green > 2 * blue)
                yellow += green > 1.2
                if kind == 'aspen':  # coloured once, the part that colours the map's bushes leaves them alone
                    self.assertAlmostEqual(red, 0.9 * 2.9)
                self.assertEqual(f['baseColorMap'], f'/assets/{old}_b.color.png')
        self.assertGreater(yellow, 10)
        loaded = [f for f in g.loadedFiles.values() if 'coast' in f or f.startswith('/temp')]
        self.assertNotIn(COAST + 'main.materials.json', loaded)  # the map has one of its materials, only the other is loaded
        g.M.onClientEndMission()
        self.assertEqual(len(g.jungleItemsPlanted()), 0)
        g.M.onClientStartMission('x')  # what is still loaded in the next level is not loaded again
        self.assertEqual({i.data.f['shapeFile'] for i in self.grow()}, shapes)

    def test_summer_autumn_summer(self):
        g = self.coast()
        self.set('season', 1)
        self.set('enabled', True)
        summer = {i.data.f['shapeFile'] for i in self.grow()}
        there = lambda: (g.snapshot(), g.coverLayers(), len(g.jungleItemsPlanted()), g.byName['dry_bush'].f['baseColorFactor'])
        before = there()
        for _ in range(2):
            rebuilt = g.calls.rebuild
            self.set('season', 2)
            autumn = {i.data.f['shapeFile'] for i in self.grow()}
            self.assertFalse(summer & autumn)
            self.assertEqual(g.calls.rebuild, rebuilt + 1)
            self.assertIn('Falling leaves', [x for x, _ in self.steps()])
            self.assertEqual(len(self.old()), 2)  # the map's trees stay out, ours are not taken for old ones
            self.set('season', 1)
            self.assertEqual({i.data.f['shapeFile'] for i in self.grow()}, summer)
            self.assertEqual(there(), before)
            self.assertNotIn('Precipitation', [getattr(o, 'class') for o in g.objects.values()])
        self.set('season', 7)
        self.assertEqual(g.files['settings/endlessSummer.json']['season'], 2)

    def test_a_tree_without_autumn_colours_stays_green(self):
        g = self.coast()
        path = COAST + 'trees_oak/tree_oak_large_a'
        self.shape(path + '.cdae', b'packed in another way')
        # the map has the same oak, and it must not be mixed up with ours
        self.lua.execute("""local oak = createObject('TSForestItemData', 'my_oak', { shapeFile = '%s.dae' })
          byName.theForest:createNewItem(oak, { p = vec3(100, 100, 10) }, 1)""" % path)
        self.set('swapTrees', False)
        self.set('enabled', True)
        planted = len(self.grow())
        self.assertIn('my_oak', self.old())
        self.assertEqual(g.lastState.green, 1)
        self.assertIsNone(g.lastState.error)
        self.set('swapTrees', True)
        self.assertGreater(len(self.grow()), planted * 0.9)
        self.assertNotIn('my_oak', self.old())
        self.assertEqual(g.lastState.counts.oldTrees, 3)
        self.assertIn(path + '.dae', {i.data.f['shapeFile'] for i in g.jungleItemsPlanted().values()})

    def test_autumn_without_east_coast_usa(self):
        g = self.start()
        self.set('season', 2)
        self.set('enabled', True)
        self.assertEqual(self.grow(), [])
        self.assertIn('East Coast USA', g.lastState.error)
        self.assertIn('es_fall_b', g.shown['desert_sand'])
        self.lua.execute('events = {}')

    def test_autumn_sun(self):
        g = self.coast()
        self.lua.execute("""core_environment.getSolarTimeOfDayValue = function(key) return key == 'afternoon' and 0.2 or key == 'evening' and 0.25 or nil end""")
        self.set('enabled', True)
        self.settle()
        self.assertAlmostEqual(g.sky.time, 0.22)
        leaves = g.byName['endlessSummer_falling_endlessSummer_leaf_gold']
        g.sky.time = 0.5  # the player makes it night: no glowing leaves, and it stays night
        g.frames(30)
        self.assertEqual(leaves.f['hidden'], '1')
        g.sky.time = 0.9
        g.frames(30)
        self.assertEqual(leaves.f['hidden'], '')
        for g.tunnel in (True, False):
            g.frames(30)
            self.assertEqual(leaves.f['hidden'], '1' if g.tunnel else '')
        self.set('sky', False)
        self.assertEqual(g.sky.time, 0.9)
        g.sky.time = 0.5
        self.set('sky', True)
        self.settle()
        self.assertEqual(g.sky.time, 0.5)
        self.set('leaves', False)
        self.assertIsNone(g.byName['endlessSummer_falling_endlessSummer_leaf_gold'])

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
            names = {n.replace('endlessSummer_bridge_', '') for n in used().keys()}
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
                    for part in ('jungle', 'grass'):
                        self.set(part, 0)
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

    def test_numpad_5_hides_the_panel(self):
        actions = json.loads((MOD / 'lua/ge/extensions/core/input/actions/endlessSummer.json').read_text())
        keys = json.loads((MOD / 'settings/inputmaps/keyboard_endlessSummer.json').read_text())
        self.assertEqual(keys, {'bindings': [{'control': 'numpad5', 'action': 'endlessSummer_panel'}]})
        press = actions['endlessSummer_panel']['onDown']
        self.start()
        g = self.lua.globals()
        g.M.requestState()
        self.assertFalse(self.state().hidden)
        self.lua.execute('extensions = extensions or {} extensions.endlessSummer = M')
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
            local map = createObject('ActionMap', 'EndlessSummerActionMap')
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

    def test_settings_of_1_4_keep_their_colour(self):
        self.start()
        self.lua.execute("files['settings/endlessSummer.json'] = { version = 4, bridge = 2 } M.onExtensionLoaded()")
        self.assertEqual(self.lua.globals().files['settings/endlessSummer.json'] and self.state_of('bridge'), 3)
        self.set('bridge', 0)
        self.set('guard', True)
        self.lua.execute("files['settings/endlessSummer.json'].bridge = 2 M.onExtensionLoaded()")
        self.assertEqual(self.state_of('bridge'), 2)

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
        glass = g.byName.endlessSummer_bridge_glass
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

    # bridges placed by hand: put() stands them on the map, the deck of each is where the fake bridge is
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
        self.lua.execute("package.loaded['ge/extensions/endlessSummer/placed'] = nil") # the game was closed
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
        self.set('enabled', True)
        self.settle()
        g.M.onClientEndMission()
        self.assertEqual(g.coverLayers(), '')
        g.M.onClientStartMission('x')
        self.settle()
        self.assertNotEqual(g.coverLayers(), '')
        self.assertGreater(len(self.grow()), 100)

    def test_odd_texture_size_is_left_alone(self):
        g = self.start(size=16384)
        self.set('enabled', True)
        self.settle()
        self.assertEqual(g.shown['desert_sand'], '/levels/x/desert_sand.png')

    def test_no_level(self):
        g = self.start()
        g.mission = ''
        self.set('enabled', True)
        g.frames(20)
        self.assertEqual(g.calls.rebuild, 0)

    def test_textures_have_the_size_their_name_says(self):
        self.start()
        lua = self.source
        for kind in ('lush', 'moss', 'fall', 'asphalt', 'gravel', 'soil'):
            for size in re.findall(r'\[(\d+)\]', re.search(r'BASE_SIZES = (.*)', lua)[1]):
                self.check(f'es_{kind}_b_{size}.color.png', size)
        for size in re.findall(r'\[(\d+)\]', re.search(r'FINE_SIZES = (.*)', lua)[1]):
            for name in (f'es_macro_b_{size}.color.png', f'es_detail_b_{size}.color.png', f'es_detail_nm_{size}.normal.png',
                         f'es_leaves_b_{size}.color.png', f'es_leaves_nm_{size}.normal.png',
                         f'es_stone_b_{size}.color.png', f'es_stone_nm_{size}.normal.png'):
                self.check(name, size)

    def check(self, name, size):
        with Image.open(MOD / 'art/endlessSummer/terrain' / name) as img:
            self.assertEqual((img.size, img.mode), ((int(size),) * 2, 'RGB'), name)

    # the big jump ------------------------------------------------------------------------------

    CLIFF = """function(x, y)
      local e = 100 + 6 * math.sin(y * 0.07) + 2 * math.sin(y * 0.31)
      if x < e then return 60 + 1.6 * math.sin(x * 0.05) + 0.35 * math.sin(x * 0.6 + y * 0.4) end
      local d = x - e
      if d < 12 then return 60 - 45 * (d / 12) ^ 0.7 end
      return 15 - math.min(10, (d - 12) * 0.05) + 1.2 * math.sin(x * 0.04) * math.cos(y * 0.05)
    end"""
    FLAT = 'function(x, y) return 20 + 0.3 * math.sin(x * 0.03) end'

    def cliff(self, ground=CLIFF, at=(-60, 0), turn=-math.pi / 2, build=True, water=None, **settings):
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
          function broken() -- a corner that is no number would take the whole mesh with it
            for _, o in pairs(objects) do for _, p in ipairs(o.parts or {{}}) do
              for _, list in ipairs({{ p.verts, p.normals, p.uvs }}) do for _, c in ipairs(list) do for _, v in pairs(c) do
                if v ~= v or math.abs(v) > 1e5 then return p.material end
              end end end
            end end
          end""")
        for key, value in {'jungle': 0, 'grass': 0, **settings}.items():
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
        t, top, tan = 0, info.top, 0.24
        cos = 1 / math.sqrt(1 + tan * tan)
        while t < 12:
            t += 0.01
            x, z = speed * cos * t, top + 0.6 + speed * cos * tan * t - 9.81 * t * t / 2
            end.append((x, z))
            road = x > info.gap and g.overlay(info.lip + x, 0, *GROUND)
            if road and z < road + 0.6:
                return end
        return None

    # what there is of the jump, for a jump along x
    def know(self, g):
        self.lua.execute("""function M_jump()
          local info = lastState.jumpInfo
          local at = files['settings/endlessSummer.json'].jumps[getMissionFilename()]
          local lip, top, land
          for x = at[1] + info.run - 2, at[1] + info.run + 2, 0.05 do
            local z = overlay(x, 0, 'race_road')
            if z then lip, top = x, z end
          end
          for x = lip + info.gap - 2, lip + info.gap + 2, 0.05 do
            if not land and overlay(x, 0, 'dirt') then land = x end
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
        self.assertAlmostEqual(info.run, now.lip + 60, delta=1)
        self.assertGreater(now.top, 63)
        # the car is on the start line, right where it stood, with its nose to the jump
        x, y, z, tx, ty = g.teleported.values()
        self.assertEqual((x, y), (-60, 0))
        self.assertAlmostEqual(tx, 1, places=3)
        self.assertAlmostEqual(z, g.overlay(x, y, 'race_road') + 0.4, delta=0.05)
        self.assertLess(z, 62.5)
        # the road is above the ground everywhere, also at its sides, and has no step a car would feel
        before = None
        x = now.first + 1
        while x < now.lip:
            road = g.overlay(x, 0, 'race_road')
            for y in (-4.9, -2, 0, 2, 4.9):
                self.assertGreater(road, self.lua.eval(f'cliff({x}, {y})') - 0.05, x)
            if before:
                self.assertLess(abs(road - before), 0.2, x)
            before = road
            x += 0.5
        # at the speed on the sign the car clears the trains and comes down on the landing, not too hard
        roof = max(g.overlay(now.lip + x / 2, 0, 'iron', 'rubber') or 0 for x in range(10, int(info.gap * 2) - 10))
        self.assertLess(roof, now.top - 2)
        for faster in (1, 1.15, 1.4):
            way = self.flight(g, info.speed / 3.6 / 1.07 * faster)
            self.assertIsNotNone(way, faster)
            for x, z in way:
                if x < info.gap - 5:
                    self.assertGreater(z, roof + 1.5)
        self.assertLess(way[-1][0], 150)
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
                self.assertIsNotNone(g.overlay(x_, 0, 'race_road'), x_)
            self.assertIsNotNone(self.flight(g, now.info.speed / 3.6 / 1.07), x)
            for q in (-4.7, -2, 0, 2, 4.7):  # the start line, white, in front of the car
                self.assertAlmostEqual(g.overlay(x + 4.45, q, 'white'), g.overlay(x + 4.45, q, 'race_road') + 0.03, delta=0.03)

    def test_hard_ground_down_to_the_bottom(self):
        g = self.cliff(jumpCount=6)
        now = self.know(g)
        info = now.info
        self.assertTrue(info.bottom)
        self.assertGreaterEqual(info.long, 380)
        self.assertAlmostEqual(g.overlay(now.last, 0, *GROUND), self.lua.eval(f'cliff({now.last}, 0)'), delta=0.4)  # one can drive on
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
        self.lua.execute("""sounds, spun, played = {}, {}, {}
          Engine = { Audio = { playOnce = function(_, name) played[#played + 1] = name end } }
          function car:resetBrokenFlexMesh() self.whole = true end
          function car:getRefNodeId() return 7 end
          function car:applyClusterVelocityScaleAdd(id, k, x, y, z) spun[#spun + 1] = { id, k, x, y, z } end
          function count() local n = 0 for name in pairs(byName) do if name:find('repair_') then n = n + 1 end end return n end
          car.x, car.y, car.z, jumps, hops = -60, 0, 61, {}, 0
          car.asked = 0""")
        g.frames(60)
        self.assertGreater(g.car.asked, 0)  # it is asked how it is
        self.assertEqual((g.car.whole, g.count(), g.hops), (None, 0, 0))
        self.lua.execute('car.speed = vec3(12, 0, 0) M.repair(car:getId())')
        for _ in range(8):
            g.M.onUpdate(0.03)
        self.assertEqual((g.car.whole, g.count()), (None, 2))  # the picture and its light are there, the car is still broken
        self.assertIn('Vehicle_Recover', g.played[1])
        for _ in range(12):
            g.M.onUpdate(0.03)
        self.assertEqual((g.car.whole, g.hops), (True, 1))
        for _ in range(20):
            g.M.onUpdate(0.03)
        cards = g.byName['endlessSummer_repair_cards']
        self.assertEqual(cards.f['collisionType'], 'None')  # nothing to drive into
        first = cards.parts
        g.M.onUpdate(0.03)
        self.assertNotEqual(str(first), str(cards.parts))  # it moves
        self.assertGreater(len(list(cards.parts[1].faces.values())), 15 * 6)
        self.assertAlmostEqual(g.car.x, -60)  # where it was
        self.lua.execute('car.speed = vec3(0, 0, 0) M.onVehicleResetted(car:getId())')
        g.frames(4)
        self.assertEqual([list(v.values()) for v in g.spun.values()], [[7, 1, 12, 0, 0]])  # it rolls on
        for _ in range(100):
            g.M.onUpdate(0.03)
        self.assertEqual((g.count(), g.hops), (0, 1))
        # not somewhere else, not when it is switched off, not another car
        self.lua.execute('car.asked, car.x = 0, 20')
        g.frames(50)
        self.assertEqual(g.car.asked, 0)
        self.lua.execute('car.x = -60 M.repair(car:getId() + 1)')
        self.set('mend', False)
        self.lua.execute('M.repair(car:getId())')
        g.frames(50)
        self.assertEqual((g.car.asked, g.hops, g.count()), (0, 1, 0))
        # the picture fails: the car is repaired all the same
        self.set('mend', True)
        self.lua.execute("real, createObject = createObject, function(c) return assert(c ~= 'PointLight') and real(c) end car.whole = nil M.repair(car:getId())")
        for _ in range(60):
            g.M.onUpdate(0.03)
        self.assertEqual((g.car.whole, g.count(), g.hops), (True, 0, 2))
        self.assertTrue(any('repair, picture' in e for e in g.events.values()))
        self.lua.execute("createObject, events = real, {}")

    def test_the_jump_goes_away_during_a_repair(self):
        g = self.cliff(jumpCount=4)
        self.lua.execute("""Engine = { Audio = { playOnce = function() end } }
          function count() local n = 0 for name in pairs(byName) do if name:find('repair_') then n = n + 1 end end return n end""")
        self.set('mend', True)
        self.lua.execute('M.repair(car:getId())')
        g.M.onUpdate(0.03)
        self.assertEqual(g.count(), 2)
        self.set('jump', 0)
        self.settle()
        self.assertEqual((g.count(), g.errors()), (0, ''))

    def test_what_the_car_is_told_at_the_start(self):
        self.start()
        lua = self.lua.execute("""local r = require('ge/extensions/endlessSummer/repair')
          sent, told = {}, {}
          local env = setmetatable({ obj = { getId = function() return 5 end, queueGameEngineLua = function(_, text) sent[#sent + 1] = text end,
              addParticleByNodesRelative = function(_, a, b, speed, kind) assert(a ~= b and speed < 0) told[#told + 1] = kind end },
            v = { data = { refNodes = { [0] = { ref = 1 } }, nodes = { { cid = 1 }, { cid = 2 }, { cid = 3 } } } },
            beamstate = { damage = 0 }, damageTracker = { getDamage = function(_, name) return dead and name == 'engineDisabled' end } }, { __index = _G })
          return function(text, damage) env.beamstate.damage = damage or 0 setfenv(assert(loadstring(text)), env)() return #sent end""")
        ask = self.lua.eval("require('ge/extensions/endlessSummer/repair').ASK")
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
                self.assertAlmostEqual(info.gap, 11 + count * (5.2 if kind == 1 else 4.7), delta=0.6)
                self.assertIsNotNone(self.flight(g, info.speed / 3.6 / 1.07), (kind, count))
                self.assertLess(info.speed, 170)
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
        self.lua.execute(f'car.x = {now.land + 60} car.z = overlay(car.x, 0, "dirt") + 0.5')
        g.M.jumpHere()  # high up on the way down: it would fall
        self.settle()
        self.assertIn('stands on the jump', self.state().jumpProblem)
        self.assertEqual(made(), first)
        self.lua.execute('car.x = -60 car.z = 61')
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
        self.assertIsNone(g.overlay(-60, 0, 'race_road'))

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
        for swap in (True, False):
            g = self.cliff(build=False, jungle=0)
            self.lua.execute("""local f = byName.theForest
              pine, stone = levelFile[1][1], levelFile[3][1]
              local n = 0
              for x = -160, 480, 9 do for y = -45, 45, 9 do
                n = n + 1
                f:createNewItem(n % 7 == 0 and stone or pine, { p = vec3(x, y, 0) }, 1)
              end end
              function count(all)
                local n = 0
                for _, o in pairs(objects) do if o.class == 'Forest' then for _, i in pairs(o.items) do
                  local p = i:getPosition()
                  if all or math.abs(p.y) < 7 and p.x > -66 and p.x < 400 or math.abs(p.y) < 38 and p.x > 100 and p.x < 125 then n = n + 1 end
                end end end
                return n
              end""")
            total, there = g.count(True), g.count()
            self.assertGreater(there, 50)
            g.M.jumpHere()
            self.settle()
            self.assertEqual(g.count(), 0)
            self.assertGreater(g.count(True), total * 0.3)  # only what is in the way
            self.set('swapTrees', swap)
            self.set('jungle', 1)  # the palms leave the place free too
            self.settle()
            self.assertEqual(g.count(), 0)
            self.set('jumpCount', 2)
            self.settle()
            self.set('jump', 0)
            self.settle()
            self.set('jungle', 0)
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
                z = (g.overlay(x, side, 'race_road') or 0) + 0.55
            else:
                if not flying:
                    flying, t = True, 0
                    vx, vz = speed * 0.972, speed * 0.233
                vz -= 9.81 * dt
                z += vz * dt
                floor = g.overlay(x, side, 'race_road', 'iron', 'rubber', *GROUND) or self.lua.eval(f'cliff({x}, {side})')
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
          if p.material == 'endlessSummer_jump_lava' then for _, v in ipairs(p.verts) do n = math.max(n, v.z + o.at.z) end end end end return n end)()""")
        self.assertGreater(lava, 12)
        self.lua.execute(f'car.x, car.y, car.z = {now.lip + 20}, 30, 16.2')
        g.frames(3)
        self.assertEqual(len(g.car.told), 1)  # once is enough
        self.assertIn('endlessSummer_lava.burn()', g.car.told[1])
        self.assertIn('endlessSummer_lava.water = false', g.car.told[1])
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
        for folder, name in (('grass', 'endlessSummer_grass'), ('autumn', 'endlessSummer_autumn_plants')):
            stage = json.loads((MOD / f'art/endlessSummer/{folder}/main.materials.json').read_text())[name]['Stages'][0]
            for key in ('baseColorMap', 'opacityMap'):
                self.assertTrue((MOD / stage[key].lstrip('/')).is_file())

    # the closed road -------------------------------------------------------------------------

    def closed(self, at=(150, -1.5), turn=-math.pi / 2, **span):
        g = self.start()
        f = dict(way=0, x=-200, y=0, half=5.5, long=300, **span) if 'half' not in span else dict(way=0, x=-200, y=0, long=300, **span)
        self.lua.execute('newSpan({ ' + ', '.join(f'{k} = {v}' for k, v in f.items()) + f' }}) carOnSpan({at[0]}, {at[1]}) car.turn = {turn}')
        self.set('jungle', 0)
        self.set('grass', 0)
        self.set('enabled', True)
        self.settle()
        g.M.closeHere()
        self.settle()
        return g

    def test_the_road_is_closed_behind_the_car(self):
        g = self.closed()
        self.assertEqual(g.errors(), '')
        info = self.state().closedInfo
        self.assertEqual((info.meteor, info.lorry, info.long), (True, True, 38))
        x, y = g.car.x, g.car.y
        # white lines in front, thin, on the road and from edge to edge, and nothing else there
        lines = [q / 4 for q in range(-24, 25) if g.overlay(x + 2.4 + 1.7 + 0.2, q / 4, 'white')]
        self.assertLess(lines[0], -4.8)
        self.assertGreater(lines[-1], 4.8)
        for q in lines:
            self.assertAlmostEqual(g.overlay(x + 4.3, q, 'white'), g.spanTop(x + 4.3, q) + 0.02, delta=0.03)
        for o in g.objects.values():
            for p in (o.parts or {}).values() if g.ours('ProceduralMesh', 'closed') and o['class'] == 'ProceduralMesh' else ():
                ahead = [v.x + o.at.x for v in p.verts.values() if v.x + o.at.x > x + 1.4]
                if p.material != 'endlessSummer_bridge_white':
                    self.assertEqual(ahead, [], p.material)
                elif ahead:
                    self.assertEqual(o.f['collisionType'], 'None')
        # two metres behind the car the way is shut over its whole width, and nothing stands in the car
        for q in range(-5, 6):
            self.assertTrue(any(g.overlay(x - 2.4 - 2.4 + k / 20, q + 0.1, 'concrete') for k in range(-9, 10)), q)
        for k in range(-24, 25, 4):
            self.assertIsNone(g.overlay(x + k / 10, y, 'concrete', 'red', 'crust', 'rust', 'closed'), k)
        self.assertGreater(g.overlay(x - 2.4 - 14.7, 0.3, 'crust'), g.spanTop(x - 17.3, 0) + 3)  # the meteor
        # it goes without a trace, and comes back with the map
        self.assertGreater(g.ours('ProceduralMesh', 'closed'), 5)
        self.set('closed', False)
        self.settle()
        self.assertEqual((g.ours('ProceduralMesh', 'closed'), g.ours('PointLight', 'closed')), (0, 0))
        self.set('closed', True)
        self.settle()
        self.assertGreater(g.ours('ProceduralMesh', 'closed'), 5)
        self.lua.execute('M.onClientEndMission()')
        self.assertEqual((g.ours('ProceduralMesh', 'closed'), g.errors()), (0, ''))
        self.lua.execute('M.onClientStartMission()')
        self.settle()
        self.assertGreater(g.ours('ProceduralMesh', 'closed'), 5)

    def test_the_closed_road_follows_a_bend_and_a_crooked_car(self):
        for bend, half, turn in ((300, 4.2, -math.pi / 2), (120, 5, 0.9 - math.pi / 2), (300, 4.2, math.pi / 2)):
            g = self.closed(at=(140, 1), turn=turn, bend=bend, half=half)
            info = self.state().closedInfo
            self.assertEqual((g.errors(), info.meteor, info.lorry), ('', True, True), bend)
            for o in g.objects.values():  # the barriers and the lines stay on the bridge
                for p in (o.parts or {}).values() if o['class'] == 'ProceduralMesh' else ():
                    if p.material in ('endlessSummer_jump_closed', 'endlessSummer_bridge_white', 'endlessSummer_jump_lava'):
                        for v in list(p.verts.values())[::7]:
                            s, q = g.spanAt(v.x + o.at.x, v.y + o.at.y)
                            self.assertLess(abs(q), half + 0.9, (bend, p.material, s - 140))

    def test_the_closed_road_with_little_room(self):
        g = self.closed(at=(14, 0), z='function() return 40 end')  # the bridge ends 14 m behind the car
        info = self.state().closedInfo
        self.assertEqual((info.meteor, info.lorry, g.errors()), (None, None, ''))
        self.assertGreater(g.ours('ProceduralMesh', 'closed'), 1)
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
            self.set('jungle', 0)
            self.set('grass', 0)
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
        self.lua.execute("""local b = require('ge/extensions/endlessSummer/bridge') local start = b.start
          seen = {} b.start = function(...) seen[#seen + 1] = ours('ProceduralMesh', 'closed') return start(...) end""")
        self.assertGreater(solid(), 5)
        self.set('bridge', 4)
        self.settle()
        self.assertEqual((list(g.seen.values())[-1], g.errors()), (0, ''))  # it is measured without the scene on it
        self.assertGreater(solid(), 5)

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


if __name__ == '__main__':
    unittest.main()
