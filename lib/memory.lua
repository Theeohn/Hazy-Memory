-- HAZY MEMORY / memory: which cells the player has cleared, map by map.
--
-- One grid per map, with a margin round it: the trees or the void past a map's
-- edge can be cleared too, and must stay clear. A cell is only ever set, never
-- unset. The grids live in mod.save, so they are saved, loaded and started
-- over with the player's own save file.
--
-- Saved form, per map: { w, h, "runs", margin }: the grid read row by row as
-- run lengths, fogged first ("37,5,80,9"). A fully explored map is one short
-- run. The margin is saved too, so a version with another one can read it.

local V = ...
local M = { PAD = 15 } -- wider than anybody sees
local PAD = M.PAD
local KEY = "maps"

local store           -- the saved table this cache was read from (nil: the save has none yet)
local known = false   -- whether `store` has been looked up at all
local grids = {}      -- [mapId] = grid
local unsaved = {}    -- grids cleared since they were last written to the store
local writtenAt = 0
M.version = 0         -- goes up whenever any cell is cleared, or a save is loaded

local function encode(grid)
  local out, value, run, bits = {}, false, 0, grid.bits
  for i = 1, grid.gw * grid.gh do
    local on = bits[i] or false
    if on ~= value then
      out[#out + 1] = run
      value, run = on, 0
    end
    run = run + 1
  end
  out[#out + 1] = run
  return table.concat(out, ",")
end

local function decode(grid, runs, pad)
  local at, on, bits = 0, false, grid.bits
  local gw, gh, shift = grid.w + 2 * pad, grid.h + 2 * pad, PAD - pad
  local last = gw * gh
  for n in tostring(runs):gmatch("%d+") do
    n = math.min(tonumber(n), last - at)
    if on then
      for i = at, at + n - 1 do
        local x, y = i % gw + shift, math.floor(i / gw) + shift
        if x >= 0 and y >= 0 and x < grid.gw and y < grid.gh then
          bits[y * grid.gw + x + 1] = true
          grid.count = grid.count + 1
        end
      end
    end
    at, on = at + n, not on
    if at >= last then break end
  end
end

-- a save loaded, or a new game begun, swaps the table under us
local function saved()
  local t = V.mod.save:get(KEY)
  if type(t) ~= "table" then t = nil end
  if t ~= store or not known then
    store, known = t, true
    for _, grid in pairs(grids) do
      if grid.image then grid.image:release() end
      if grid.data then grid.data:release() end
    end
    grids, unsaved = {}, {} -- (what was not saved goes with the save it belonged to)
    M.version = M.version + 1
  end
  return t
end

-- Write what is new into mod.save. Done as the game saves, and every couple of
-- seconds in between: writing a map out at every step is work a slow handheld
-- would feel.
function M.flush()
  saved()
  if next(unsaved) == nil then return end
  if not store then
    store = {}
    V.mod.save:set(KEY, store)
  end
  for grid in pairs(unsaved) do store[grid.id] = { grid.w, grid.h, encode(grid), PAD } end
  unsaved, writtenAt = {}, love.timer.getTime()
end

function M.sync()
  saved()
  if next(unsaved) ~= nil and love.timer.getTime() - writtenAt > 2 then M.flush() end
end

function M.grid(id, w, h)
  local all = saved()
  local grid = grids[id]
  if grid and (w == nil or (grid.w == w and grid.h == h)) then return grid end
  local row = all and all[id]
  if w == nil then
    if type(row) ~= "table" then return nil end
    w, h = tonumber(row[1]), tonumber(row[2])
    if not (w and h) then return nil end
  end
  grid = { id = id, w = w, h = h, gw = w + 2 * PAD, gh = h + 2 * PAD, bits = {}, count = 0, stamp = 0 }
  if type(row) == "table" and row[1] == w and row[2] == h then
    decode(grid, row[3], tonumber(row[4]) or PAD)
  end
  grids[id] = grid
  return grid
end

function M.has(grid, x, y)
  x, y = x + PAD, y + PAD
  if x < 0 or y < 0 or x >= grid.gw or y >= grid.gh then return false end
  return grid.bits[y * grid.gw + x + 1] == true
end

-- clear a circle of `r` cells round (cx, cy) in the map's own cells
function M.clear(grid, cx, cy, r)
  local reach = r * r + r -- the rounded circle: no single-cell spikes
  local gw, gh, bits, new = grid.gw, grid.gh, grid.bits, 0
  local x0, y0, x1, y1 = gw, gh, -1, -1
  for dy = -r, r do
    local y = cy + dy + PAD
    if y >= 0 and y < gh then
      for dx = -r, r do
        local x = cx + dx + PAD
        if x >= 0 and x < gw and dx * dx + dy * dy <= reach then
          local i = y * gw + x + 1
          if not bits[i] then
            bits[i] = true
            new = new + 1
            if x < x0 then x0 = x end
            if x > x1 then x1 = x end
            if y < y0 then y0 = y end
            if y > y1 then y1 = y end
          end
        end
      end
    end
  end
  if new == 0 then return false end
  grid.count = grid.count + new
  grid.stamp = grid.stamp + 1
  M.version = M.version + 1
  -- the part of the picture to redraw (nothing drawn yet: all of it)
  local d = grid.dirty
  if d then
    d[1], d[2] = math.min(d[1], x0), math.min(d[2], y0)
    d[3], d[4] = math.max(d[3], x1), math.max(d[4], y1)
  elseif grid.data then
    grid.dirty = { x0, y0, x1, y1 }
  end
  unsaved[grid] = true
  return true
end

return M
