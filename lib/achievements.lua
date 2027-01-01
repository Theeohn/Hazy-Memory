-- HAZY MEMORY / achievements: this mod's own list, through Recomp Achievements'
-- provider API (github.com/ElvieBlooms/recomp_achievements).
--
-- That mod is optional: without it nothing here runs. With it, what is counted
-- is what the save already remembers (lib/atlas), so everything cleared before
-- counts too. Only three things are noted down here as they happen: places
-- reached, tiles cleared from the air, and trainers in the fog.

local V = ...
local M = {}
local PROVIDER = "hazy-memory" -- the saved records hang on it: never change it
local VERSION = "1.0.0"

-- ------- places, by their names without a version's prefix

local KANTO = { "PALLET_TOWN", "VIRIDIAN_CITY", "PEWTER_CITY", "CERULEAN_CITY", "VERMILION_CITY", "LAVENDER_TOWN",
  "CELADON_CITY", "FUCHSIA_CITY", "SAFFRON_CITY", "CINNABAR_ISLAND" }
local JOHTO = { "NEW_BARK_TOWN", "CHERRYGROVE_CITY", "VIOLET_CITY", "AZALEA_TOWN", "GOLDENROD_CITY",
  "ECRUTEAK_CITY", "OLIVINE_CITY", "CIANWOOD_CITY", "MAHOGANY_TOWN", "BLACKTHORN_CITY" }
local HOENN = { "LITTLEROOT_TOWN", "OLDALE_TOWN", "PETALBURG_CITY", "RUSTBORO_CITY", "DEWFORD_TOWN",
  "SLATEPORT_CITY", "MAUVILLE_CITY", "VERDANTURF_TOWN", "FALLARBOR_TOWN", "LAVARIDGE_TOWN", "FORTREE_CITY",
  "LILYCOVE_CITY", "MOSSDEEP_CITY", "SOOTOPOLIS_CITY", "PACIFIDLOG_TOWN", "EVER_GRANDE_CITY" }
local SEVII = { "SEVII_ONE_ISLAND", "TWO_ISLAND", "THREE_ISLAND", "FOUR_ISLAND", "FIVE_ISLAND", "SIX_ISLAND",
  "SEVEN_ISLAND" }
local SAFARI = { "SAFARI_ZONE_CENTER", "SAFARI_ZONE_EAST", "SAFARI_ZONE_NORTH", "SAFARI_ZONE_WEST" }
local CHAMBERS = {}
for _, name in ipairs({ "MONEAN", "LIPTOO", "WEEPTH", "DILFORD", "SCUFIB", "RIXY", "VIAPOIS" }) do
  CHAMBERS[#CHAMBERS + 1] = "SEVEN_ISLAND_TANOBY_RUINS_" .. name .. "_CHAMBER"
end

-- every map of the running game whose name matches
local function like(pattern)
  local out = {}
  for name in pairs(V.atlas.data()) do
    if name:find(pattern) then out[#out + 1] = name end
  end
  table.sort(out)
  return out
end

local FAMILY = { red = "gen1", blue = "gen1", yellow = "gen1", gold = "gen2", silver = "gen2", crystal = "gen2",
  ruby = "rse", sapphire = "rse", emerald = "rse", firered = "frlg", leafgreen = "frlg" }

-- ------- the list
--
-- Besides the fields the API takes, each says what earns it:
--   tiles    that many tiles cleared       clear   all of these maps cleared
--   world    that share of the overworld   reach   all of these maps entered
--   part     a part of this map cleared

local function forest()
  return { id = "viridian_forest", title = "Can't See the Forest", points = 10, clear = { "VIRIDIAN_FOREST" },
    description = "Fully clear Viridian Forest." }
end
local function kantoPlaces()
  return {
    { id = "seafoam", title = "Sea Fog", points = 15, clear = like("^SEAFOAM_ISLANDS_"), unit = "FLOORS",
      description = "Fully clear the Seafoam Islands." },
    { id = "safari_zone", title = "Safari Guide", points = 15, clear = SAFARI, unit = "AREAS",
      description = "Fully clear all four areas of the Safari Zone." },
    { id = "cycling_road", title = "Downhill, No Brakes", points = 10, clear = { "ROUTE_17" },
      description = "Clear all of Cycling Road." },
    { id = "cerulean_cave", title = "The Unknown Dungeon", points = 25, clear = like("^CERULEAN_CAVE_"),
      unit = "FLOORS", description = "Fully clear Cerulean Cave." },
  }
end
local function powerPlant()
  return { id = "power_plant", title = "Who Turned Out the Lights?", points = 15, clear = { "POWER_PLANT" },
    description = "Fully clear the Power Plant." }
end

local OWN = {
  gen1 = function()
    local list = kantoPlaces()
    table.insert(list, 1, forest())
    list[#list + 1] = powerPlant()
    return list, KANTO, "Fully clear every town and city."
  end,
  gen2 = function()
    local both = {}
    for _, t in ipairs(JOHTO) do both[#both + 1] = t end
    for _, t in ipairs(KANTO) do both[#both + 1] = t end
    return {
      { id = "ruins_of_alph", title = "Written in Stone", points = 15, clear = like("^RUINS_OF_ALPH_"),
        unit = "AREAS", description = "Fully clear the Ruins of Alph and the chambers under them." },
      { id = "ilex_forest", title = "Tree Cover", points = 10, clear = { "ILEX_FOREST" },
        description = "Fully clear Ilex Forest." },
      { id = "ice_path", title = "On Thin Ice", points = 15, clear = like("^ICE_PATH_"), unit = "FLOORS",
        description = "Fully clear the Ice Path." },
      { id = "whirl_islands", title = "Eye of the Whirlpool", points = 15, reach = { "WHIRL_ISLAND_LUGIA_CHAMBER" },
        description = "Reach the deepest chamber of the Whirl Islands." },
      powerPlant(),
      { id = "two_regions", title = "Two Regions, One Map", points = 25, clear = both, unit = "TOWNS",
        description = "Fully clear every town and city in Johto and Kanto." },
      { id = "silver_cave", title = "Someone's at the Top", points = 25, reach = { "SILVER_CAVE_ROOM_3" },
        description = "Reach the end of the cave on Mt. Silver." },
    }, JOHTO, "Fully clear every town and city in Johto."
  end,
  rse = function()
    return {
      { id = "mt_chimney", title = "Where There's Smoke", points = 10, reach = { "MT_CHIMNEY" },
        description = "Reach the summit of Mt. Chimney." },
      { id = "ash", title = "That's Not Fog", points = 10, clear = { "ROUTE113" },
        description = "Fully clear Route 113, falling ash and all." },
      { id = "desert", title = "That's Not Fog Either", points = 10, part = "ROUTE111",
        description = "Fully clear the desert on Route 111." },
      { id = "mt_pyre", title = "...there's Pyre", points = 10, reach = { "MT_PYRE_SUMMIT" },
        description = "Reach the summit of Mt. Pyre." },
      { id = "abandoned_ship", title = "Ghost Ship", points = 15, clear = like("^ABANDONED_SHIP_"),
        unit = "AREAS", description = "Fully clear the Abandoned Ship." },
      { id = "underwater", title = "Murky Depths", points = 25, unit = "ROUTES",
        clear = like(V.version() == "emerald" and "^UNDERWATER_ROUTE" or "^UNDERWATER%d$"),
        description = "Fully clear every underwater route in the open sea." },
      { id = "shoal_cave", title = "Low Tide, High Tide", points = 15, unit = "TIDES",
        reach = { "SHOAL_CAVE_LOW_TIDE_ENTRANCE_ROOM", "SHOAL_CAVE_HIGH_TIDE_ENTRANCE_ROOM" },
        description = "See Shoal Cave at both tides." },
      { id = "sky_pillar", title = "Head Above the Clouds", points = 25, reach = { "SKY_PILLAR_TOP" },
        description = "Reach the top of Sky Pillar." },
    }, HOENN, "Fully clear every town and city."
  end,
  frlg = function()
    local list = kantoPlaces()
    table.insert(list, 1, forest())
    list[#list + 1] = powerPlant()
    list[#list + 1] = { id = "sevii", title = "Island Hopper", points = 25, clear = SEVII, unit = "TOWNS",
      description = "Fully clear the towns on all seven Sevii Islands." }
    list[#list + 1] = { id = "mt_ember", title = "Mind the Lava", points = 15, reach = { "MT_EMBER_SUMMIT" },
      description = "Reach the summit of Mt. Ember." }
    list[#list + 1] = { id = "lost_cave", title = "Lost and Found", points = 15,
      clear = like("^FIVE_ISLAND_LOST_CAVE_ROOM"), unit = "ROOMS", description = "Clear every room of Lost Cave." }
    list[#list + 1] = { id = "tanoby", title = "Seven Chambers", points = 15, reach = CHAMBERS, unit = "CHAMBERS",
      description = "Visit all seven Tanoby chambers." }
    return list, KANTO, "Fully clear every town and city in Kanto."
  end,
}

local function definitions()
  local own, towns, townText = OWN[FAMILY[V.version()] or "gen1"]()
  local list = {
    { id = "tiles_1000", title = "Out of the Fog", points = 5, tiles = 1000, description = "Clear 1,000 tiles." },
    { id = "tiles_3000", title = "Breaking Through", points = 10, tiles = 3000, description = "Clear 3,000 tiles." },
    { id = "tiles_6000", title = "Clearer by the Mile", points = 15, tiles = 6000,
      description = "Clear 6,000 tiles." },
    { id = "tiles_10000", title = "Crystal Clear", points = 25, tiles = 10000, description = "Clear 10,000 tiles." },
    { id = "one_route", title = "Nothing Left to See", points = 10, route = true,
      description = "Fully clear a route." },
    { id = "town_planner", title = "Town Planner", points = 90, clear = towns, unit = "TOWNS",
      description = townText },
    { id = "world_50", title = "Halfway There", points = 100, world = 50,
      description = "Clear 50% of the overworld." },
    { id = "world_100", title = "The Whole Picture", points = 100, world = 100, -- (100 is the most there is)
      description = "Clear 100% of the overworld: every tile you can walk or surf to." },
    { id = "fog_trainer", title = "Where'd You Come From?", points = 10, hidden = true, event = true,
      description = "Get spotted by a trainer standing in the fog." },
  }
  if V.other("Free-Roam") then
    list[#list + 1] = { id = "birds_eye", title = "Bird's-Eye View", points = 10, goal = 1000, unit = "TILES",
      air = true, description = "Clear 1,000 tiles from the air with Free Roam." }
  end
  for _, d in ipairs(own) do list[#list + 1] = d end
  for _, d in ipairs(list) do
    if d.tiles then d.goal, d.unit = d.tiles, "TILES" end
    if d.world then d.goal, d.unit = d.world, "PCT" end
    local maps = d.clear or d.reach
    if maps and #maps > 1 then d.goal = #maps else d.unit = d.goal and d.unit or nil end
  end
  return list
end

-- ------- Recomp Achievements

local FIELDS = { "id", "title", "description", "points", "goal", "unit", "hidden" }
local handle, list
local sent = {}      -- [id] = what it was last told
local wait = 0

local function connect()
  if V.generation >= 4 then return end -- (Recomp Achievements does not know these games yet)
  local found = V.other("recomp_achievements")
  local api = found and found.exports
  if type(api) ~= "table" or type(api.connect) ~= "function" then return end
  if tostring(api.apiVersion or ""):match("^(%d+)") ~= "1" then
    V.warnOnce("achievements", "Recomp Achievements API " .. tostring(api.apiVersion) .. " is not one this mod knows")
    return
  end
  local made, code = api.connect(PROVIDER, { name = "Hazy Memory", version = VERSION, tab = "HAZY MEMORY" })
  if not made then return V.warnOnce("achievements", code) end
  list = definitions()
  for _, d in ipairs(list) do
    local plain = {}
    for _, field in ipairs(FIELDS) do plain[field] = d[field] end
    local ok, err, message = made:register(plain)
    if not ok then V.warnOnce("achievement " .. d.id, tostring(err) .. " " .. tostring(message)) end
  end
  handle, V.atlas.on = made, true
  if api.events and api.events.ready then
    V.mod.events:on(api.events.ready, function() sent, V.atlas.dirty = {}, true end)
  end
end

-- (false: not taken, to be told again)
local function tell(d, value)
  if sent[d.id] == value then return true end
  local ok, code
  if d.goal then ok, code = handle:setProgress(d.id, value) else ok, code = handle:unlock(d.id) end
  if ok or code == "already_unlocked" then
    sent[d.id] = value
    return true
  end
  if code ~= "no_save" and code ~= "rate_limited" then V.warnOnce("achievement " .. d.id, code) end
  return false
end

local function among(maps, set)
  local n = 0
  for _, name in ipairs(maps) do if set[name] then n = n + 1 end end
  return n
end

local function report()
  local sum, kept = V.atlas.sum(), V.atlas.store()
  local seen, all = kept and kept.seen or {}, true
  for _, d in ipairs(list) do
    local n = 0
    if d.tiles then n = math.min(sum.cells, d.tiles)
    elseif d.world then
      n = math.min(math.floor(sum.world * 100 + 1e-9), sum.world < 1 and 99 or 100, d.world)
    elseif d.clear then
      n = among(d.clear, sum.done)
      if not d.goal and n < #d.clear then n = 0 end
    elseif d.reach then n = among(d.reach, seen)
    elseif d.part then n = sum.part[d.part] and 1 or 0
    elseif d.air then n = math.min(kept and kept.air or 0, d.goal)
    elseif d.route then
      for name in pairs(sum.done) do if name:find("^ROUTE_?%d") then n = 1 end end
    end
    if n > 0 and not tell(d, n) then all = false end
  end
  return all
end

-- ------- what happens

local pendingFog = false

-- a trainer at this cell of the current map has just seen the player
function M.spotted(x, y)
  local scene = handle and V.fog.scene()
  if not (scene and x and y) or V.fog.cleared(x, y) then return end
  local dx, dy, r = x - scene.cx, y - scene.cy, scene.clear
  if dx * dx + dy * dy > r * r + r then pendingFog = true end
end

-- this many tiles were just cleared from the air
function M.fromAbove(n)
  if not handle then return end
  local kept = V.atlas.store(true)
  kept.air = (tonumber(kept.air) or 0) + n
  V.atlas.dirty = true
end

local lastMap, epoch
function M.frame()
  wait = wait - 1
  if not handle then
    if wait <= 0 then
      wait = 120
      connect()
    end
    if not handle then return end
  end
  if epoch ~= V.memory.epoch then
    epoch, lastMap, sent, pendingFog = V.memory.epoch, nil, {}, false
  end
  V.atlas.frame()
  local scene = V.fog.whereabouts()
  if scene and scene.mapId ~= lastMap then
    lastMap = scene.mapId
    local kept, name = V.atlas.store(true), V.atlas.name(lastMap)
    for _, d in ipairs(list) do
      for _, place in ipairs(d.reach or {}) do
        if place == name and not kept.seen[name] then
          kept.seen[name], V.atlas.dirty = true, true
        end
      end
    end
  end
  if pendingFog and tell({ id = "fog_trainer" }, 1) then pendingFog = false end
  if V.atlas.dirty and wait <= 0 then
    wait = 20
    V.atlas.dirty = false
    if not report() then V.atlas.dirty = true end
  end
end

function M.install()
  -- Gen 2 and 3 say so the moment a trainer sees you; Gen 1 only once they have
  -- walked up, so there lib/gen1 watches for the "!" instead
  if V.generation == 1 then return end
  V.mod.events:on("world.trainer_engaged", function(event)
    local npc = type(event) == "table" and event.sight and event.npc
    if npc then V.try("spotted", M.spotted, npc.cellX, npc.cellY) end
  end)
end

M.definitions = definitions
return M
