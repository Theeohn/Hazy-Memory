-- HAZY MEMORY / landmarks: the cells of a map a building stands on. Buildings
-- are tall, so their silhouettes show in the fog.
--
-- The vanilla tilesets are listed in lib/landmark_data.lua. A tileset that is
-- not listed (a mod's new town) is read from its doors: the solid cells joined
-- to one, up to 4 to either side and 5 up.

local V = ...
local M = {}
local DATA = V.require("landmark_data")

local sets = {}
local function setOf(text)
  if sets[text] then return sets[text] end
  local set = {}
  for from, to in text:gmatch("(%d+)%-?(%d*)") do
    for id = tonumber(from), tonumber(to) or tonumber(from) do set[id] = true end
  end
  sets[text] = set
  return set
end

-- Each generation's reader: which pieces a cell is made of, whether it is
-- solid, and whether they are building pieces (nil: a tileset with no list).
local function reader(map)
  local def = map.def
  if V.generation == 3 then
    local kind = tonumber(def.mapType)
    if not (kind and kind >= 1 and kind <= 3) then return nil end -- towns, cities, routes
    local layout = def.midLayout
    if not layout then return nil end
    local version = V.version()
    local family = (version == "firered" or version == "leafgreen") and "frlg"
      or version == "emerald" and "emerald" or "rs"
    local lists, split = DATA[family], family == "frlg" and 640 or 512
    local pair = tostring(def.pair or layout.pair)
    local second = pair:match("^general__(.+)$") or pair:match("^(.+)_outdoor$")
    local general, own = setOf(lists.general), second and lists[second] and setOf(lists[second])
    local more = DATA[family .. "_more"]
    local general2, own2 = more and setOf(more.general), more and more[second] and setOf(more[second])
    return {
      solid = function(x, y) return (layout:collAt(x, y) or 0) ~= 0 end,
      -- a piece of a building even where one can walk behind it
      always = more and second and function(x, y)
        local id = layout:midAt(x, y)
        local set = id and (id < split and general2 or id >= split and own2)
        return set and set[id] == true
      end,
      building = second and function(x, y)
        local id = layout:midAt(x, y)
        if not id then return false end
        if id < split then return general[id] == true end
        if not own then return nil end
        return own[id] == true
      end,
    }
  end
  local Map = V.engine(V.generation == 2 and "src.world.gen2.Map" or "src.world.Map")
  if not (Map and map.map and (Map.isOutside or Map.isOutdoor)(def)) then return nil end
  local list = DATA[V.generation == 2 and "gen2" or "gen1"][def.tileset]
  local set, live = list and setOf(list), map.map
  local walk = live.isWalkableCell or live.isWalkable
  return {
    solid = function(x, y) return not walk(live, x, y) end,
    building = set and function(x, y)
      local n = 0
      for i = 0, 3 do
        if set[live:tileAt(x * 2 + i % 2, y * 2 + math.floor(i / 2)) or -1] then n = n + 1 end
      end
      return n >= 2
    end,
  }
end

-- From the cells to an outline: small gaps in a building are filled (a window
-- or a doorway drawn in the ground's own pieces), and the ends of its roof are
-- marked to be cut to a slope. 1 whole, 2 left end, 3 right end, 4 both.
local function shape(cells, w, h)
  local function at(x, y) return x >= 0 and y >= 0 and x < w and y < h and cells[y * w + x] ~= nil end
  for _ = 1, 2 do
    local fill = {}
    for y = 0, h - 1 do
      for x = 0, w - 1 do
        if not at(x, y) and (at(x - 1, y) or at(x - 2, y)) and (at(x + 1, y) or at(x + 2, y))
          and (at(x, y - 1) or at(x, y + 1)) then
          fill[#fill + 1] = y * w + x
        end
      end
    end
    for _, i in ipairs(fill) do cells[i] = true end
  end
  local out = {}
  for i in pairs(cells) do
    local x, y = i % w, math.floor(i / w)
    local left = not at(x - 1, y) and not at(x, y - 1) and at(x, y + 1)
    local right = not at(x + 1, y) and not at(x, y - 1) and at(x, y + 1)
    out[i] = left and right and 4 or left and 2 or right and 3 or 1
  end
  return out
end

local function build(map)
  local read = reader(map)
  if not read then return nil end
  local w, h, cells, any = map.w, map.h, {}, false
  local function put(x, y) cells[y * w + x] = true; any = true end
  local unknown = read.building == nil
  if read.building then
    for y = 0, h - 1 do
      for x = 0, w - 1 do
        local yes = read.building(x, y)
        if yes == nil then unknown = true end
        if yes and read.solid(x, y) or read.always and read.always(x, y) then put(x, y) end
      end
    end
  end
  local place = DATA.places[map.id]
  if place then
    for y = place[2], place[4] do for x = place[1], place[3] do put(x, y) end end
  end
  for _, warp in ipairs(map.def.warps or {}) do
    local x, y = tonumber(warp.x), tonumber(warp.y)
    if x and y and x >= 0 and x < w and y > 0 and y < h then
      if cells[(y - 1) * w + x] then
        put(x, y) -- the door itself
      elseif unknown and read.solid(x, y - 1) then
        local queue, seen = { { x, y } }, { [y * w + x] = true }
        while #queue > 0 do
          local at = table.remove(queue)
          put(at[1], at[2])
          for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, -1 }, { 0, 1 } }) do
            local nx, ny = at[1] + d[1], at[2] + d[2]
            local i = ny * w + nx
            if nx >= 0 and nx < w and ny >= 0 and ny <= y and math.abs(nx - x) <= 4 and y - ny <= 5
              and not seen[i] and read.solid(nx, ny) then
              seen[i] = true
              queue[#queue + 1] = { nx, ny }
            end
          end
        end
      end
    end
  end
  return any and shape(cells, w, h) or nil
end

local cache = {}
function M.of(map)
  if V.generation >= 4 then return V.arm.buildings(map) end -- (there they are models of their own)
  local hit = cache[map.id]
  if hit and hit.def == map.def and hit.w == map.w then return hit.cells end
  local ok, cells = pcall(build, map)
  if not ok then
    V.warnOnce("landmarks " .. tostring(map.id), cells)
    cells = nil
  end
  cache[map.id] = { def = map.def, w = map.w, cells = cells }
  return cells
end

return M
