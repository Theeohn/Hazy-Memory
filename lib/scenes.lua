-- HAZY MEMORY / scenes: the fog makes way while the story plays.
--
-- When the game takes over and shows you something, you see it: the fog thins out,
-- and closes again once you have control back. Nothing is remembered from it --
-- you were shown the place, you have not been there.
--
-- A scene is a script that walks somebody about, or takes the camera off you. Not
-- a talk, a shop, a sign or a door, however long, or every chat would lift the fog
-- off half the town; nor a trainer who has spotted you and comes over.
--
-- The arm of each game answers M.watch():
--   { script = one is running, key = the map, x, y = the player,
--     actors = { { who, x, y }, ... }          in cells
--     camera = it is somewhere else, film = it is a scene whatever the script does,
--     trainer = one is walking up }

local V = ...
local M = {}

local OPENS, CLOSES = 0.45, 0.8 -- seconds
local GRACE = 0.6               -- a scene may be several scripts, one after the other
local WALK, LEAD = 1.9, 3.9     -- cells somebody, or you, must have been walked

local amount, last, shownAt = 0, nil, -1e9
local script, key, trainer, playing = false, nil, false, false
local walked = {}

-- a trainer has spotted the player (an arm may know before it shows)
local spottedAt = -1e9
function M.trainer()
  spottedAt = love.timer.getTime() -- (it may be told just before the script begins)
  if not playing then trainer = true end
end

-- how far somebody has been walked since the script began; being put somewhere
-- else at once is no walk
local function path(who, x, y)
  local at = walked[who]
  if not at then
    walked[who] = { x, y, 0 }
    return 0
  end
  local d = math.abs(x - at[1]) + math.abs(y - at[2])
  if d <= 1.5 then at[3] = at[3] + d end
  at[1], at[2] = x, y
  return at[3]
end

function M.update()
  local now = love.timer.getTime()
  local dt = last and math.min(0.1, now - last) or 0
  last = now
  local info = V.arm and V.arm.watch and V.try("scenes", V.arm.watch)
  if info and info.script then
    if not script then walked, trainer, playing = {}, info.trainer or now - spottedAt < 1, false end
    if info.key ~= key then walked = {} end
    script, key = true, info.key
    if info.trainer and not playing then trainer = true end
    if not (playing or trainer) then
      if info.camera then playing = true end
      for _, a in ipairs(info.actors or {}) do
        if a[1] and a[2] and a[3] and path(a[1], a[2], a[3]) > WALK then playing = true end
      end
      if info.x and info.y and path(M, info.x, info.y) > LEAD then playing = true end
    end
    if playing then shownAt = now end
  else
    script, playing, trainer, key = false, false, false, info and info.key
  end
  if info and info.film then shownAt = now end
  if now - shownAt < GRACE then amount = math.min(1, amount + dt / OPENS)
  else amount = math.max(0, amount - dt / CLOSES) end
end

-- how far the fog has made way: 0 not at all, 1 altogether
function M.lift() return amount * amount * (3 - 2 * amount) end
return M
