-- HAZY MEMORY / minimap: a round map over the picture, following the player.
-- It shows the map you are on, under the same fog as the world, and lifts
-- with it: what you have cleared there is clear here.

local V = ...
local M = {}
local RADIUS = 30     -- in the game's own pixels
local CELLS = 16      -- cells from the middle to the rim
local SIZES = { small = 0.5525, medium = 0.65, large = 0.85 } -- of all of it, rim and arrow too
local TAU = math.pi * 2
local RIM = 3.4       -- how wide the rim is, in the game's own pixels

-- the rim is a ball's: its upper half, its lower half
local THEMES = {
  poke = { { 0.90, 0.20, 0.20 }, { 0.96, 0.96, 0.96 } },
  great = { { 0.20, 0.45, 0.88 }, { 0.96, 0.96, 0.96 } },
  ultra = { { 0.98, 0.80, 0.16 }, { 0.17, 0.17, 0.19 } },
  master = { { 0.52, 0.24, 0.72 }, { 0.96, 0.96, 0.96 } },
}
local FOG = { 0.66, 0.71, 0.78 }
local LINE = { 0.05, 0.06, 0.09 }

local TURN = { up = 0, north = 0, right = 0.25, east = 0.25, down = 0.5, south = 0.5, left = 0.75, west = 0.75 }

-- what is not cleared yet, over the map picture (the mask's red channel)
local SHADER = [[
extern vec3 fog;
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
  return vec4(fog, 1.0 - smoothstep(0.0, 0.5, Texel(tex, tc).r));
}
]]
local shader

-- One of the game's own pixels, in window units. (Not the viewport's `scale`:
-- one engine gives that in units, another in the screen's finer pixels.)
local function unitOf(vp)
  return vp.gameHeight / (V.generation >= 4 and 192 or V.generation == 3 and 160 or 144)
end

-- the middle of the map, clear of a phone's notch and rounded corners
local function where(vp, reach)
  local x0, y0, w, h = 0, 0, vp.width, vp.height
  local SafeArea = V.engine("src.core.SafeArea")
  if SafeArea and SafeArea.rect then
    local ok, sx, sy, sw, sh = pcall(SafeArea.rect)
    if ok and sx and sy and sw and sh and sw > 0 and sh > 0 then x0, y0, w, h = sx, sy, sw, sh end
  end
  -- with both screens of a DS on show it keeps to the upper one
  local game = V.generation >= 4 and V.mod.game
  if game and game.dualScreen and vp.gameWidth then
    x0, y0, w, h = vp.gameX, vp.gameY, vp.gameWidth, vp.gameHeight
  end
  local corner = V.option("corner", V.generation >= 4 and "topright" or "topleft")
  local x = (corner == "topright" or corner == "bottomright") and x0 + w - reach or x0 + reach
  local y = (corner == "bottomleft" or corner == "bottomright") and y0 + h - reach or y0 + reach
  return x, y
end

-- The map is drawn on a square of its own, and that square through a disc: a
-- stencil would do too, but not every canvas the game may be drawn on has one.
local square, disc
local function squareOf(G, r, fine)
  local dpi = (G.getDPIScale and G.getDPIScale() or 1) * (fine or 1)
  local size = math.max(8, math.ceil(2 * r * dpi))
  if not square or square:getWidth() ~= size then
    if square then square:release() end
    square = G.newCanvas(size, size, { dpiscale = 1 })
    square:setFilter("linear", "linear")
  end
  if not disc then
    local points = { { 0, 0, 0.5, 0.5 } }
    for i = 0, 72 do
      local c, s = math.cos(i / 72 * TAU), math.sin(i / 72 * TAU)
      points[#points + 1] = { c, s, 0.5 + c / 2, 0.5 + s / 2 }
    end
    disc = G.newMesh(points, "fan", "static")
  end
  disc:setTexture(square)
  return square, size
end

function M.wanted()
  if V.generation >= 4 then return V.option("mapPlace", "second") == "world" and V.arm.state() == "world" end
  local mode = V.option("minimap", "start")
  if mode == "off" then return false end
  local state = V.arm.state()
  if state == nil then return false end
  return mode == "both" or mode == state
end

-- the square: the map picture, the doors, the fog
function M.paint(G, place, terrain, r, fine)
  local canvas, size = squareOf(G, r, fine)
  local cell = size / 2 / CELLS
  local left, top = size / 2 - (place.x + 0.5) * cell, size / 2 - (place.y + 0.5) * cell
  G.push("all")
  G.reset()
  G.setCanvas(canvas)
  -- past the edge of the map: more fog, or nothing with the fog off
  local fog = V.fog.enabled()
  if fog then G.clear(FOG[1], FOG[2], FOG[3], 1) else G.clear(0.10, 0.12, 0.16, 1) end
  -- one map, or the squares a DS game's is laid out in
  local parts = place.parts or { place }
  for _, part in ipairs(parts) do
    local picture = terrain
    if place.parts then picture = V.terrain.square(place.scene, part) end
    if picture then
      G.draw(picture, left + (part.ox or 0) * cell, top + (part.oy or 0) * cell, 0,
        cell * part.w / picture:getWidth(), cell * part.h / picture:getHeight())
    end
  end
  local function cleared(x, y)
    for _, part in ipairs(parts) do
      local mx, my = x - (part.ox or 0), y - (part.oy or 0)
      if mx >= 0 and my >= 0 and mx < part.w and my < part.h or not place.parts then
        return V.memory.has(V.memory.grid(part.id, part.w, part.h), mx, my)
      end
    end
    return false
  end
  for _, warp in ipairs(place.doors or place.def.warps or {}) do
    local x, y = tonumber(warp.x), tonumber(warp.y)
    if x and y and (not fog or cleared(x, y)) then
      local mx, my, dot = left + (x + 0.5) * cell, top + (y + 0.5) * cell, math.max(1.5, cell * 0.45)
      G.setColor(LINE)
      G.circle("fill", mx, my, dot * 1.6)
      G.setColor(1, 0.80, 0.28, 1)
      G.circle("fill", mx, my, dot)
    end
  end
  if fog then
    shader = shader or G.newShader(SHADER)
    shader:send("fog", FOG)
    G.setShader(shader)
    G.setColor(1, 1, 1, 1)
    local pad = V.memory.PAD
    for _, part in ipairs(parts) do
      local image = V.fog.mapImage(part)
      image:setFilter("linear", "linear")
      G.draw(image, left + ((part.ox or 0) - pad) * cell, top + ((part.oy or 0) - pad) * cell, 0, cell, cell)
      image:setFilter("nearest", "nearest")
    end
  end
  G.pop()
end

function M.draw(vp)
  if not M.wanted() then return end
  local place = V.arm.place()
  if not place then return end
  local terrain = not place.parts and V.terrain.of(place)
  if not (terrain or place.parts) then return end
  local G = love.graphics
  local unit = unitOf(vp) * (SIZES[V.option("size", "medium")] or SIZES.medium)
  -- the later screens have more, smaller pixels: same size on glass
  local r = RADIUS * unit * (V.generation >= 4 and 1.38 or V.generation == 3 and 1.15 or 1)
  local cx, cy = where(vp, r + (2 * RIM + 1) * unit)
  M.disc(place, terrain, cx, cy, r, unit)
end

-- The DS games, on the second screen: (cx, cy) and how far the rim reaches are in the
-- game's own pixels. fine: how many real ones make one of them.
function M.drawIn(cx, cy, reach, fine)
  if V.option("mapPlace", "second") ~= "second" then return end
  local place = V.arm.place()
  if not place then return end
  local unit = reach / (RADIUS * 1.38 + RIM + 0.8)
  M.disc(place, nil, cx, cy, RADIUS * 1.38 * unit, unit, fine)
end

function M.disc(place, terrain, cx, cy, r, unit, fine)
  local G = love.graphics
  G.push("all")
  local theme = THEMES[V.option("theme", "poke")] or THEMES.poke
  local rim = r + RIM * unit
  G.setColor(LINE)
  G.circle("fill", cx, cy, rim + 0.8 * unit, 96)
  G.setColor(theme[1])
  G.arc("fill", cx, cy, rim, math.pi, TAU, 48)
  G.setColor(theme[2])
  G.arc("fill", cx, cy, rim, 0, math.pi, 48)
  G.setColor(LINE)
  G.rectangle("fill", cx - rim, cy - 0.6 * unit, 2 * rim, 1.2 * unit) -- where the halves meet
  G.circle("fill", cx, cy, r + 0.8 * unit, 96)
  M.paint(G, place, terrain, r, fine)
  G.setColor(1, 1, 1, 1)
  G.setBlendMode("alpha", "premultiplied")
  G.draw(disc, cx, cy, 0, r, r)
  G.setBlendMode("alpha", "alphamultiply")

  G.translate(cx, cy)
  G.rotate((TURN[tostring(place.facing):lower()] or 0.5) * TAU)
  local a = math.max(2.4 * unit, r / CELLS * 0.95)
  G.setColor(0.05, 0.06, 0.09, 1)
  G.polygon("fill", 0, -a * 1.55, a * 1.3, a * 1.25, 0, a * 0.7, -a * 1.3, a * 1.25)
  G.setColor(0.94, 0.27, 0.25, 1)
  G.polygon("fill", 0, -a, a * 0.78, a * 0.78, 0, a * 0.38, -a * 0.78, a * 0.78)
  G.pop()
end

return M
