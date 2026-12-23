-- HAZY MEMORY / atlas: how much of each map there is to clear, and how much of
-- that is still left. Only the achievements ask, so without them nothing runs.
--
-- "To clear" is every tile a player can stand on, surf or dive to; never the
-- trees and walls round it, and never a corner nobody can get to. atlas_data
-- says where each map's parts start; the rest of a part is found by walking it
-- in the game's own map, a little each frame.
--
-- A map's row is kept in the save next to its memory:
--   { cells cleared, tiles left, tiles in all, length of the saved runs, left in the part }
-- The length tells a row that no longer belongs to its memory (saves made
-- before there were rows, or by a version without them).

local V = ...
local M = {}
local KEY = "atlas"
local VERSION = 1
local BUDGET = 0.0015 -- seconds a frame
local WHOLE = 0.8     -- a map is only "clear" when this much of it was found at all

M.dirty = true        -- a row has changed since the achievements last looked

-- a part of a map that counts by itself
local PARTS = { ROUTE111 = { 0, 37, 39, 88 } } -- the desert

-- ------- names and data

local SETS = { red = "rb", blue = "rb", yellow = "yellow", gold = "gs", silver = "gs", crystal = "crystal",
  ruby = "rs", sapphire = "rs", emerald = "emerald", firered = "frlg", leafgreen = "frlg" }
local names = {}
function M.name(id)
  local hit = names[id]
  if not hit then
    hit = V.generation == 3 and tostring(id):gsub("^%u%u_", "") or tostring(id)
    names[id] = hit
  end
  return hit
end

local data
function M.data()
  if not data then data = V.require("atlas_data")[SETS[V.version()] or ""] or {} end
  return data
end

-- ------- what is kept in the save

local rows, epoch = nil, nil
local queue, queued = {}, {}
local job

local function enqueue(id)
  if queued[id] then return end
  queued[id] = true
  queue[#queue + 1] = id
end

function M.store(make)
  local t = V.mod.save:get(KEY)
  if type(t) ~= "table" or t.v ~= VERSION then
    if not make then return nil end
    t = { v = VERSION, maps = {}, seen = {}, air = 0 }
    V.mod.save:set(KEY, t)
  end
  return t
end

function M.rows() return rows or {} end

local function keep(id, row)
  local t = M.store(true)
  t.maps[id], rows = row, t.maps
  M.dirty = true
end

-- a save loaded: the rows it lacks are worked out again
local function sync()
  local all = V.memory.all()
  if epoch == V.memory.epoch then return end
  epoch = V.memory.epoch
  queue, queued, job = {}, {}, nil
  local t = M.store()
  rows = t and t.maps or {}
  M.dirty = true
  for id, saved in pairs(all or {}) do
    local row = rows[id]
    if type(saved) == "table" and (type(row) ~= "table" or row[4] ~= #tostring(saved[3])) then enqueue(id) end
  end
end

-- this map's memory was just written to the save, as `length` bytes of runs
function M.note(grid, length)
  if not M.on or epoch ~= V.memory.epoch then return end
  if grid.want then
    keep(grid.id, { grid.cells, grid.left, grid.total, length, grid.part })
  elseif not M.data()[M.name(grid.id)] then
    keep(grid.id, { grid.cells, 0, 0, length })
  else
    enqueue(grid.id)
  end
end

-- ------- a map's own tiles

-- fn(x, y) -> nil (solid), 1 (land) or 2 (water), and its height in Gen 3
local function reader(id)
  local game = V.mod.game
  if V.generation == 3 then
    local Map = V.engine("src.core.game3.map")
    local Collision = V.engine("src.core.game3.collision")
    local Permissions = V.engine("src.core.CollPermissions")
    local def = game.data.maps[id]
    local layout = def and Map and Map.ensureMidLayout(game, id, def)
    if not (layout and Collision and Permissions) then return nil end
    return function(x, y)
      if Collision.isWaterOn(def, x, y) then return 2, layout:elevAt(x, y) end
      local kind = layout:collAt(x, y)
      if Permissions.isLedge(kind) or not Permissions.isWalkable(kind) then return nil end
      return 1, layout:elevAt(x, y)
    end
  end
  local map
  if V.generation == 2 then
    local world = game.world
    local def = world and world.maps and world.maps[id]
    map = def and V.arm.mapOf(world, id, def)
  else
    local def = game.data.maps[id]
    local tileset = def and game.data.tilesets[def.tileset]
    map = tileset and require("src.world.Map").new(def, tileset)
  end
  if not map then return nil end
  local walk = map.isWalkableCell or map.isWalkable
  return function(x, y)
    if map:isWaterCell(x, y) then return 2 end
    return walk(map, x, y) and 1 or nil
  end
end

-- may one go from a tile of this kind and height to one of that?
local function joined(kind, height, kind2, height2)
  if not height or height == height2 then return true end
  if height == 0 or height == 15 or height2 == 0 or height2 == 15 then return true end
  return kind ~= kind2 and height + height2 == 4 -- (land at 3, water at 1)
end

-- the tiles to clear, as a set of the grid's own cells
function M.survey(grid)
  local entry = M.data()[M.name(grid.id)]
  local tile = reader(grid.id)
  if not tile then return nil end
  local w, h, gw, pad = grid.w, grid.h, grid.gw, V.memory.PAD
  local kinds, heights, n = {}, {}, w * h
  for i = 0, n - 1 do
    kinds[i], heights[i] = tile(i % w, math.floor(i / w))
    if i % 200 == 199 then coroutine.yield() end
  end
  local seen, stack, top = {}, {}, 0
  local function visit(from, i)
    if seen[i] or not kinds[i] then return end
    if from and not joined(kinds[from], heights[from], kinds[i], heights[i]) then return end
    seen[i] = true
    top = top + 1
    stack[top] = i
  end
  for s = 3, #entry do visit(nil, entry[s]) end
  local steps = 0
  while top > 0 do
    local i = stack[top]
    top = top - 1
    local x = i % w
    if x > 0 then visit(i, i - 1) end
    if x < w - 1 then visit(i, i + 1) end
    if i >= w then visit(i, i - w) end
    if i < n - w then visit(i, i + w) end
    steps = steps + 1
    if steps % 200 == 0 then coroutine.yield() end
  end
  local part = PARTS[M.name(grid.id)]
  local want, total = {}, 0
  for i in pairs(seen) do
    local x, y = i % w, math.floor(i / w)
    local inside = part and x >= part[1] and y >= part[2] and x <= part[3] and y <= part[4]
    want[(y + pad) * gw + x + pad + 1] = inside and 2 or 1
    total = total + 1
  end
  return want, total, part ~= nil
end

local function count(id)
  local grid = V.memory.live(id) or V.memory.peek(id)
  if not grid then return end
  local want, total, part = nil, 0, false
  if M.data()[M.name(id)] then
    want, total, part = M.survey(grid)
    if not want then return "later" end -- (the game has not got its maps up yet)
  end
  -- (no pause from here on: the memory must not move under the count)
  local left, inPart, bits = 0, 0, grid.bits
  for i, kind in pairs(want or {}) do
    if not bits[i] then
      left = left + 1
      if kind == 2 then inPart = inPart + 1 end
    end
  end
  grid.want, grid.left, grid.total, grid.part = want or {}, left, total, part and inPart or nil
  if not V.memory.pending(grid) then
    local saved = V.memory.all()
    saved = saved and saved[id]
    if saved then keep(id, { grid.cells, left, total, #tostring(saved[3]), grid.part }) end
  end
end

-- ------- every frame

function M.frame()
  sync()
  local now = love.timer.getTime
  local stop = now() + BUDGET
  repeat
    if not job then
      local id = table.remove(queue)
      if not id then return end
      queued[id] = nil
      job = coroutine.create(function() return count(id) and id end)
    end
    local ok, said = coroutine.resume(job)
    if not ok then V.warnOnce("atlas", said) end
    if coroutine.status(job) == "dead" then job = nil end
    if ok and said then
      enqueue(said)
      return
    end
  until now() >= stop
end

function M.busy() return job ~= nil or #queue > 0 end

-- ------- what the achievements ask

-- how much of a map is clear, 0 to 1 (1 only when it all is)
local function share(row, entry)
  if type(row) ~= "table" or not row[3] or row[3] < entry[1] * WHOLE then return 0 end
  return row[2] <= 0 and 1 or 1 - row[2] / row[3]
end

-- { cells = every tile cleared, anywhere; world = 0 to 1 of the overworld;
--   done = { [name] = true }, part = { [name] = true } }
function M.sum()
  local cells, have, total, done, part = 0, 0, 0, {}, {}
  local byName = {}
  for id, row in pairs(M.rows()) do
    if type(row) == "table" then
      cells = cells + (tonumber(row[1]) or 0)
      byName[M.name(id)] = row
      if row[5] == 0 then part[M.name(id)] = true end
    end
  end
  for name, entry in pairs(M.data()) do
    local s = share(byName[name], entry)
    if s >= 1 then done[name] = true end
    if entry[2] == 1 then
      total = total + entry[1]
      have = have + (s >= 1 and entry[1] or math.min(s * entry[1], entry[1] - 1))
    end
  end
  return { cells = cells, world = total > 0 and have / total or 0, done = done, part = part }
end

return M
