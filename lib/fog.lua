-- HAZY MEMORY / fog: works out what is clear, and covers the rest.
--
-- Everything is measured in map cells (16 x 16 world pixels), never in screen
-- pixels, so zooming out shows more fog, not more map.
--
-- MASK. A small canvas, one pixel per cell, over the part of the world in
-- view: red where the player has cleared the cell, green where a building
-- stands, blue next to one. It is redrawn only when something in it changes. The fog is that
-- canvas drawn over the world through a shader, which adds the clear circle
-- round the player, the soft edge and the drifting shades of grey.

local V = ...
local M = {}
local CELL = 16
local MARGIN = 6 -- cells the mask reaches past the view, so a step rarely redraws it

-- how far the player sees, in cells
M.LEVELS = { thin = 11, foggy = 9, dense = 6 }
M.NIGHT_SHRINK = 3
M.FLIGHT_GROW = 2

local FOG = { 0.66, 0.71, 0.78 }
local DARK = { 0.05, 0.06, 0.10 } -- in a cave FLASH has not lit

-- up in the air on Free Roam's FLIGHT (never the game's own FLY)?
local function flying()
  local roam = V.other("Free-Roam")
  local fn = roam and roam.exports and roam.exports.isFlying
  if type(fn) ~= "function" then return false end
  local ok, yes = pcall(fn)
  return ok and yes == true
end

-- The view from the air is wider by day and by night alike, except with NIGHT
-- FOG on: that is a sky too dark to see far from.
function M.radius()
  local clear = M.LEVELS[V.option("level", "foggy")] or M.LEVELS.foggy
  if V.option("nightFog", false) then
    return V.clock.isNight() and clear - M.NIGHT_SHRINK or clear
  end
  return flying() and clear + M.FLIGHT_GROW or clear
end

local SHADER = [[
varying LOVE_HIGHP_OR_MEDIUMP vec2 place; // where on the mask, 0 to 1
#ifdef VERTEX
vec4 position(mat4 transform_projection, vec4 vertex_position) {
  place = VertexTexCoord.xy;
  return transform_projection * vertex_position;
}
#endif
#ifdef PIXEL
// a phone's own default is too coarse to place a tile (and effect() below is
// declared at that default, so it keeps it)
#if defined(GL_ES) && defined(GL_FRAGMENT_PRECISION_HIGH)
precision highp float;
#endif
extern vec2 size;      // the mask, in cells
extern vec2 origin;    // its top left cell
extern vec2 player;    // the middle of the player, in cells
extern float clear;    // how far the player sees
extern vec3 lit;       // a dark cave's own light: centre and radius, in cells
extern vec3 fog;
extern vec4 fade;      // a screen fade: the colour, and how far along it is
extern float drift;

float hash(vec2 p) {
  vec3 q = fract(vec3(p.xyx) * 0.1031);
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
// Does a building stand here? Its cells are 1 whole, 2 and 3 the left and right
// end of the roof, cut to a slope, 4 both at once.
const float BLUR = 0.6; // cells
float building(Image mask, vec2 at) {
  float kind = floor(Texel(mask, (floor(at) + 0.5) / size).g * 255.0 + 0.5);
  vec2 f = fract(at);
  if (kind == 2.0) return step(1.0, f.x + f.y);
  if (kind == 3.0) return step(f.x, f.y);
  if (kind == 4.0) return step(abs(f.x - 0.5) * 2.0, f.y);
  return step(0.5, kind);
}
mediump vec4 effect(mediump vec4 color, Image mask, mediump vec2 tc, mediump vec2 sc) {
  vec2 at = (floor(place * size * 16.0) + 0.5) / 16.0; // whole world pixels
  vec4 m = Texel(mask, at / size);
  vec2 cell = origin + at;
  // solid, but for a soft edge under a cell wide
  float a = smoothstep(clear, clear + 0.8, distance(cell, player));
  a *= 1.0 - smoothstep(0.0, 0.5, m.r);
  a *= 1.0 - step(lit.z, distance(cell, lit.xy));
  vec2 p = cell + 256.0; // (no seam where a map's cells turn negative)
  float n = noise(p * 0.22 + vec2(drift, drift * 0.4)) * 0.65
          + noise(p * 0.55 - vec2(drift * 0.7, drift * 0.2)) * 0.35;
  // a building: its silhouette, no more, blurred as fog would blur it
  float shape = 0.0;
  if (a > 0.0 && m.b > 0.0) { // (blue: one is within a cell of here)
    for (int i = 0; i < 20; i++) {
      float turn = float(i) * 2.39996, reach = sqrt((float(i) + 0.5) / 20.0) * BLUR;
      shape += building(mask, at + reach * vec2(cos(turn), sin(turn)));
    }
    shape = smoothstep(0.0, 1.0, shape / 20.0);
  }
  vec3 c = mix(fog * (0.90 + 0.20 * n) * (1.0 - 0.24 * shape), fade.rgb, fade.a);
  return vec4(c, a) * color;
}
#endif
]]

local shader
local function getShader()
  if shader == nil then
    local ok, made = pcall(love.graphics.newShader, SHADER)
    if ok then
      shader = made
    else
      shader = false
      V.warn("this device can't draw the fog", made)
    end
  end
  return shader or nil
end

function M.enabled()
  return V.option("enabled", true) and getShader() ~= nil
end

-- ------- the world as the arm of this generation described it
--
-- scene = { mapId, maps = { { id, w, h, ox, oy, def, map }, ... }, px, py, dark, room, lit }
--   maps: the current map first, then the connected ones, offsets in cells
--   px, py: the player's top left corner in the current map's world pixels
--   dark: a cave FLASH has not lit; room: indoors, with nothing past the walls
--   lit: how far a dark Gen 3 cave lets the player see, in cells
local scene
function M.scene() return scene end

local lastKey
function M.look(next_)
  if not M.enabled() then
    scene = nil
    return false
  end
  scene = next_
  if not scene then return false end
  V.memory.sync()
  scene.cx = math.floor((scene.px + CELL / 2) / CELL)
  scene.cy = math.floor((scene.py + CELL / 2) / CELL)
  scene.clear = M.radius()
  -- nobody clears what the dark keeps from them
  if scene.lit then scene.clear = math.min(scene.clear, scene.lit) end
  local ids = {}
  for i, map in ipairs(scene.maps) do ids[i] = map.id end
  scene.around = table.concat(ids, " ")
  local key = table.concat({ scene.around, scene.cx, scene.cy, scene.clear, V.memory.version }, ":")
  if key ~= lastKey then
    local r = scene.clear
    for _, map in ipairs(scene.maps) do
      local x, y, reach = scene.cx - map.ox, scene.cy - map.oy, r + V.memory.PAD
      if x >= -reach and y >= -reach and x < map.w + reach and y < map.h + reach then
        local new = V.memory.clear(V.memory.grid(map.id, map.w, map.h), x, y, r)
        if new and new > 0 and flying() then V.achievements.fromAbove(new) end
      end
    end
    lastKey = table.concat({ scene.around, scene.cx, scene.cy, scene.clear, V.memory.version }, ":")
  end
  return true
end

-- has the player cleared this cell (in the current map's cells)?
function M.cleared(x, y)
  if not scene then return true end
  for _, map in ipairs(scene.maps) do
    local mx, my = x - map.ox, y - map.oy
    if mx >= 0 and my >= 0 and mx < map.w and my < map.h then
      return V.memory.has(V.memory.grid(map.id, map.w, map.h), mx, my)
    end
  end
  local home = scene.maps[1]
  return V.memory.has(V.memory.grid(home.id, home.w, home.h), x, y)
end

function M.clearedPixel(px, py)
  return M.cleared(math.floor((px + CELL / 2) / CELL), math.floor((py + CELL / 2) / CELL))
end

-- Somebody the story has brought in stays in sight even over the fog: a
-- trainer who has spotted you, a character walking on in a scene.
local shown = setmetatable({}, { __mode = "k" })
function M.show(who) if who then shown[who] = true end end
function M.hides(who, px, py)
  if shown[who] then return false end
  return not M.clearedPixel(px, py)
end

-- ------- the mask

local function mapImage(map)
  local grid = V.memory.grid(map.id, map.w, map.h)
  local buildings = V.landmarks.of(map)
  if grid.image and grid.drawn == grid.stamp and grid.buildings == buildings then return grid.image end
  local data, from = grid.data, grid.dirty
  if not data or grid.buildings ~= buildings then from = nil end -- all of it
  if not data then
    data = love.image.newImageData(grid.gw, grid.gh)
    grid.data = data
  end
  local bits, gw, pad, w, h = grid.bits, grid.gw, V.memory.PAD, map.w, map.h
  local function tall(x, y)
    return x >= 0 and y >= 0 and x < w and y < h and buildings[y * w + x] or nil
  end
  local x0, y0, x1, y1 = 0, 0, gw - 1, grid.gh - 1
  if from then x0, y0, x1, y1 = from[1], from[2], from[3], from[4] end
  for y = y0, y1 do
    for x = x0, x1 do
      local mx, my, kind, near = x - pad, y - pad, 0, 0
      if buildings then
        kind = tall(mx, my) or 0
        if kind > 0 or tall(mx - 1, my) or tall(mx + 1, my) or tall(mx, my - 1) or tall(mx, my + 1)
          or tall(mx - 1, my - 1) or tall(mx + 1, my - 1) or tall(mx - 1, my + 1) or tall(mx + 1, my + 1) then
          near = 1
        end
      end
      data:setPixel(x, y, bits[y * gw + x + 1] and 1 or 0, kind / 255, near, 1)
    end
  end
  grid.dirty = nil
  if grid.image then
    grid.image:replacePixels(data)
  else
    grid.image = love.graphics.newImage(data)
    grid.image:setFilter("nearest", "nearest")
  end
  grid.drawn, grid.buildings = grid.stamp, buildings
  return grid.image
end
M.mapImage = mapImage

local mask = { x = 0, y = 0, w = 0, h = 0 }

-- Bring the mask up to date for a view `vw` x `vh` world pixels, whose top
-- left corner is at (camX, camY). Called before the world is drawn: changing
-- canvas in the middle of it would undo Free Roam's smooth scrolling.
function M.prepare(camX, camY, vw, vh)
  if not scene then return end
  local x0, y0 = math.floor(camX / CELL), math.floor(camY / CELL)
  local cw, ch = math.ceil(vw / CELL) + 1, math.ceil(vh / CELL) + 1
  local fits = mask.canvas and mask.w >= cw and mask.h >= ch
    and mask.w <= cw + 4 * MARGIN and mask.h <= ch + 4 * MARGIN
  local covers = fits and mask.around == scene.around and x0 >= mask.x and y0 >= mask.y
    and x0 + cw <= mask.x + mask.w and y0 + ch <= mask.y + mask.h
  if covers and mask.version == V.memory.version then return end
  local G = love.graphics
  if not fits then
    if mask.canvas then mask.canvas:release() end
    mask.w, mask.h = cw + 2 * MARGIN, ch + 2 * MARGIN
    mask.canvas = G.newCanvas(mask.w, mask.h, { dpiscale = 1 })
    mask.canvas:setFilter("linear", "linear")
  end
  if not covers then
    mask.x = x0 - math.floor((mask.w - cw) / 2)
    mask.y = y0 - math.floor((mask.h - ch) / 2)
  end
  mask.around, mask.version = scene.around, V.memory.version
  local pad = V.memory.PAD
  G.push("all")
  G.reset()
  G.setCanvas(mask.canvas)
  if scene.room then
    -- round a room there is nothing at all: only the room itself is foggy
    G.clear(1, 0, 0, 1)
    G.setColor(0, 0, 0, 1)
    for _, map in ipairs(scene.maps) do
      G.rectangle("fill", map.ox - mask.x, map.oy - mask.y, map.w, map.h)
    end
    G.setColor(1, 1, 1, 1)
  else
    G.clear(0, 0, 0, 1)
  end
  G.setBlendMode("lighten", "premultiplied")
  for _, map in ipairs(scene.maps) do
    local x, y = map.ox - pad - mask.x, map.oy - pad - mask.y
    if x < mask.w and y < mask.h and x + map.w + 2 * pad > 0 and y + map.h + 2 * pad > 0 then
      G.draw(mapImage(map), x, y)
    end
  end
  G.pop()
end

-- Draw the fog over what is on the current canvas. (camX, camY) is the world
-- pixel at (ox, oy) there, sx and sy the size of a world pixel.
-- opts.lit = { x, y, r } (cells), opts.fade = { r, g, b, amount }
local NO_FADE = { 0, 0, 0, 0 }
local ALL_LIT = { 0, 0, 1e6 }
function M.draw(camX, camY, ox, oy, sx, sy, opts)
  local sh = getShader()
  if not (scene and mask.canvas and sh) then return end
  local G = love.graphics
  G.push("all")
  G.setShader(sh)
  sh:send("size", { mask.w, mask.h })
  sh:send("origin", { mask.x, mask.y })
  sh:send("player", { scene.px / CELL + 0.5, scene.py / CELL + 0.5 })
  sh:send("clear", scene.clear + 0.5)
  sh:send("lit", opts and opts.lit or ALL_LIT)
  sh:send("fog", scene.dark and DARK or FOG)
  sh:send("fade", opts and opts.fade or NO_FADE)
  sh:send("drift", (love.timer.getTime() * 0.06) % 512)
  G.setColor(1, 1, 1, 1)
  G.setBlendMode("alpha", "alphamultiply")
  G.draw(mask.canvas, ox + (mask.x * CELL - camX) * sx, oy + (mask.y * CELL - camY) * sy,
    0, CELL * sx, CELL * sy)
  G.pop()
end

-- A Game Boy palette fade (BGP byte) as a colour for the fog to follow: the
-- fewer shades are left, the nearer the screen is to one plain colour.
function M.fadeOf(byte)
  if not byte or byte == 0xE4 then return nil end
  local low, high, sum = 3, 0, 0
  for i = 0, 3 do
    local shade = math.floor(byte / 4 ^ i) % 4
    low, high, sum = math.min(low, shade), math.max(high, shade), sum + shade
  end
  local left = (high - low) / 3
  if left >= 1 then return nil end
  local c = (sum / 4 > 1.5) and 0 or 1
  return { c, c, c, 1 - left }
end

return M
