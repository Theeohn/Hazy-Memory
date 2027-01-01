-- HAZY MEMORY / clock: is it night? Only NIGHT FOG asks.
--
-- The first of these that has an answer decides:
--   1. a source another mod registered (exports.registerTimeSource)
--   2. the engine's own time-of-day hook, world.tod (Gen 1 and 2), when a mod
--      is listening on it
--   3. a time locked in Day & Night's own option (Ruby / Sapphire / Emerald)
--   4. WoobleSpawns' published period()
--   5. the hour Papermon's 3D view is lit for, when a mod gives it one
--   6. the game's own clock (Gold / Silver / Crystal, Ruby / Sapphire / Emerald,
--      HeartGold / SoulSilver)
--   7. the device's clock (Red / Blue / Yellow, FireRed / LeafGreen)
-- Hours count as night from 8 PM to 4 AM. Gold / Silver / Crystal answer with
-- their own word (NITE, from 6 PM), and HeartGold / SoulSilver with theirs, so the
-- fog turns with the game's colours.

local V = ...
local M = { NIGHT_FROM = 20, NIGHT_TO = 4 }

local WORDS = {
  NIGHT = true, LATE_NIGHT = true, NITE = true, DARK = true, MIDNIGHT = true,
  DAY = false, MORN = false, MORNING = false, NOON = false, AFTERNOON = false,
  EVENING = false, EVE = false, DUSK = false, DAWN = false,
}

-- "night" / "NITE" / true / an hour 0-23 -> true or false; nil: no answer
function M.read(value)
  local kind = type(value)
  if kind == "boolean" then return value end
  if kind == "string" then return WORDS[value:upper()] end
  if kind == "number" and value == value then
    local hour = math.floor(value) % 24
    return hour >= M.NIGHT_FROM or hour < M.NIGHT_TO
  end
  return nil
end

local sources, order = {}, {}

function M.register(id, fn)
  assert(type(id) == "string" and id ~= "", "registerTimeSource needs an id")
  assert(type(fn) == "function", "registerTimeSource needs a function")
  if not sources[id] then order[#order + 1] = id end
  sources[id] = fn
  M.forget()
end

function M.unregister(id)
  if not sources[id] then return end
  sources[id] = nil
  for i = #order, 1, -1 do
    if order[i] == id then table.remove(order, i) end
  end
  M.forget()
end

-- the newest registration is asked first
local function fromSources()
  for i = #order, 1, -1 do
    local ok, value = pcall(sources[order[i]])
    if not ok then
      V.warnOnce("time source " .. order[i], value)
    else
      local night = M.read(value)
      if night ~= nil then return night end
    end
  end
  return nil
end

local function world()
  local game = V.mod.game
  if type(game) ~= "table" then return nil end
  return V.generation == 2 and game.world or game.overworld
end

local function fromHook()
  if V.generation >= 3 then return nil end
  local Runtime = V.engine("src.mods.Runtime")
  if not (Runtime and Runtime.wantsHook and Runtime.wantsHook("world.tod")) then return nil end
  local w = world()
  return w and M.read(w.tod)
end

local function fromDayNight()
  if V.generation ~= 3 or not V.other("day_night") then return nil end
  local game = V.mod.game
  local all = game and game.mods and game.mods.modOptions
  local set = all and all.day_night
  return set and M.read(set.time) -- "auto" is no answer
end

local function fromSpawns()
  local spawns = V.other("modern_spawns")
  local fn = spawns and spawns.exports and spawns.exports.period
  if type(fn) ~= "function" then return nil end
  return M.read(fn())
end

local function fromPapermon()
  local found = V.other("papermon")
  local day = found and found.exports and found.exports.timeOfDay
  if type(day) ~= "table" or type(day.hours) ~= "function" then return nil end
  return M.read(day.hours())
end

local function fromGame()
  if V.generation == 2 then
    local w = world()
    return w and M.read(w.tod)
  end
  if V.generation >= 4 then
    local now = V.mod.world and V.mod.world:clock()
    return now and M.read(now.period)
  end
  if V.generation ~= 3 then return nil end
  local Rtc = V.engine("src.core.game3.rtc")
  local Runtime = V.engine("src.core.game3.runtime")
  local session = Runtime and Runtime.getSession and Runtime.getSession()
  if not (Rtc and session and Rtc.enabled and Rtc.enabled(session)) then return nil end
  local offset = session.localTimeOffset
  if type(offset) ~= "table" then offset = Rtc.newTime(0, 0, 0, 0) end
  local now = Rtc.calcTimeDifferenceRtc(Rtc.getInfo(session), offset)
  return now and M.read(tonumber(now.hours))
end

local function fromDevice()
  return M.read(tonumber(os.date("%H")))
end

local CHAIN = {
  { "registered", fromSources }, { "world.tod", fromHook }, { "day_night", fromDayNight },
  { "modern_spawns", fromSpawns }, { "papermon", fromPapermon }, { "game", fromGame }, { "device", fromDevice },
}

-- asked every frame, answered from the chain once a second
local cached, source, at = nil, nil, -1
function M.forget() cached = nil end

function M.isNight()
  local now = love.timer.getTime()
  if cached ~= nil and now - at < 1 then return cached, source end
  at = now
  for _, link in ipairs(CHAIN) do
    local ok, night = pcall(link[2])
    if not ok then
      V.warnOnce("clock " .. link[1], night)
    elseif night ~= nil then
      cached, source = night, link[1]
      return cached, source
    end
  end
  cached, source = false, "none"
  return cached, source
end

return M
