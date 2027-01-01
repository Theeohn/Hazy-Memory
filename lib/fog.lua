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

-- how far the player sees, in cells (whole ones: lib/memory clears by the cell)
M.LEVELS = { thin = 6, foggy = 5, dense = 4 }
M.NIGHT = { thin = 4, foggy = 3, dense = 2 } -- with NIGHT FOG on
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
  local level = V.option("level", "foggy")
  if not M.LEVELS[level] then level = "foggy" end
  local clear = M.LEVELS[level]
  if V.option("nightFog", false) then
    return V.clock.isNight() and M.NIGHT[level] or clear
  end
  return flying() and clear + M.FLIGHT_GROW or clear
end

local NOISE = [[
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
float drifting(vec2 cell, float drift) {
  vec2 p = cell + 256.0; // (no seam where a map's cells turn negative)
  return noise(p * 0.22 + vec2(drift, drift * 0.4)) * 0.65
       + noise(p * 0.55 - vec2(drift * 0.7, drift * 0.2)) * 0.35;
}
]]

M.NOISE, M.FOG, M.DARK = NOISE, FOG, DARK -- (lib/gen4 and lib/gen5 have shaders of their own)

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
extern float lift;     // a scene is on: how far the fog has made way

]] .. NOISE .. [[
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
  a *= 1.0 - lift;
  float n = drifting(cell, drift);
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

-- The same fog over a picture somebody else drew in 3D (lib/view3d): each pixel is
-- traced back to its place on the map first, through the lens it was drawn with.
local SHADER_3D = [[
varying LOVE_HIGHP_OR_MEDIUMP vec2 spread; // where on the picture, 0 to 1
#ifdef VERTEX
vec4 position(mat4 transform_projection, vec4 vertex_position) {
  spread = VertexTexCoord.xy;
  return transform_projection * vertex_position;
}
#endif
#ifdef PIXEL
// (as above: effect() keeps a phone's own default, or it would not compile there)
#if defined(GL_ES) && defined(GL_FRAGMENT_PRECISION_HIGH)
precision highp float;
#endif
extern highp Image depths;
extern bool deep;        // is there a depth to read?
extern Image mask;
extern highp vec2 size;
extern highp vec2 origin;
extern highp vec2 player;
extern highp float clear;
extern highp vec4 lens;  // along the floor, up, what bends the far away, the depth's own scale
extern highp vec4 frame; // the middle of the view on the map, and how many cells it spans
extern highp float middle;
extern highp float stretch; // how much deeper than the map a floor is drawn
extern highp vec4 spot;  // a dark cave's light: the view in the game's pixels, its radius
extern highp vec2 grain; // a pixel of the depth
extern bool room;
extern bool small;       // a room shown whole, with nothing round it
extern highp vec2 walls; // how big the room is
extern bool flipped;
extern vec3 fog;
extern highp float drift;
extern float lift;       // a scene is on: how far the fog has made way
]] .. NOISE .. [[
// where a pixel is: x and y on the map, and how high (NOTHING: nobody drew here)
const highp float NOTHING = -100.0;
highp vec3 place(highp vec2 uv) {
  highp vec2 q = (uv - vec2(0.5, middle)) * frame.zw;
  if (deep) {
    highp float z = Texel(depths, uv).r * 2.0 - 1.0;
    if (z < 0.9999) {
      highp float far = z / (z * lens.z - lens.w);
      q *= max(0.25, 1.0 - far * lens.z);
      highp float whole = lens.x * lens.x + lens.y * lens.y;
      highp vec2 at = vec2(q.y * lens.x + far * lens.y, far * lens.x - q.y * lens.y) / whole;
      return vec3(frame.x + q.x, frame.y + at.x / stretch, at.y);
    }
  }
  highp float slope = max(0.05, lens.x + q.y * lens.y * lens.z); // the sky, or no depth: the floor there
  highp float y = q.y / slope;
  return vec3(frame.x + q.x * (1.0 - y * lens.y * lens.z), frame.y + y / stretch, NOTHING);
}
vec4 known(highp vec2 cell) {
  highp vec2 at = (cell - origin) / size;
  if (at.x < 0.0 || at.y < 0.0 || at.x > 1.0 || at.y > 1.0) return vec4(0.0, 0.0, 0.0, 1.0);
  return Texel(mask, at);
}
float covered(highp vec2 uv) {
  highp vec3 at = place(uv);
  highp vec2 cell = at.xy;
  // the dark round a room is no fog
  bool past = cell.x < 0.0 || cell.y < 0.0 || cell.x > walls.x || cell.y > walls.y;
  if (room && at.z <= NOTHING && (small || past)) return 0.0;
  return smoothstep(clear, clear + 0.8, distance(cell, player)) * (1.0 - smoothstep(0.0, 0.5, known(cell).r));
}
float stands(highp vec2 cell) {
  return step(0.5 / 255.0, known(origin + floor(cell - origin) + 0.5).g);
}
float building(highp vec2 uv) {
  highp vec3 at = place(uv);
  float on = stands(at.xy);
  if (at.z > 1.2) { // the eaves reach out over the cells beside it
    on = max(on, max(stands(at.xy - vec2(0.6, 0.0)), stands(at.xy + vec2(0.6, 0.0))));
    on = max(on, max(stands(at.xy - vec2(0.0, 0.6)), stands(at.xy + vec2(0.0, 0.6))));
  }
  return on;
}
mediump vec4 effect(mediump vec4 color, Image picture, mediump vec2 tc, mediump vec2 sc) {
  vec4 under = Texel(picture, spread);
  highp vec2 uv = flipped ? vec2(spread.x, 1.0 - spread.y) : spread;
  // (four neighbours smooth the outline of what stands before the fog)
  float a = covered(uv) * 0.4
    + 0.15 * (covered(uv + vec2(grain.x, 0.0)) + covered(uv - vec2(grain.x, 0.0))
            + covered(uv + vec2(0.0, grain.y)) + covered(uv - vec2(0.0, grain.y)));
  if (spot.z >= 0.0) a *= 1.0 - smoothstep(max(0.0, spot.z - 1.6), spot.z, length((uv - 0.5) * spot.xy));
  a *= 1.0 - lift;
  if (a <= 0.0) return under;
  float shape = 0.0;
  if (!room) {
    highp vec2 cellSize = 0.5 / frame.zw;
    for (int i = 0; i < TAPS; i++) {
      float turn = float(i) * 2.39996, reach = sqrt((float(i) + 0.5) / float(TAPS));
      shape += building(uv + reach * cellSize * vec2(cos(turn), sin(turn)));
    }
    shape = smoothstep(0.0, 1.0, shape / float(TAPS));
  }
  // the shades drift over the floor alone, or they would draw the trees in it
  highp vec2 q = (uv - vec2(0.5, middle)) * frame.zw;
  highp float y = q.y / max(0.05, lens.x + q.y * lens.y * lens.z);
  float n = drifting(frame.xy + vec2(q.x * (1.0 - y * lens.y * lens.z), y / stretch), drift);
  vec3 c = fog * (0.90 + 0.20 * n) * (1.0 - 0.24 * shape);
  return vec4(mix(under.rgb, c, a), max(under.a, a));
}
#endif
]]

local shader3d
local function getShader3d()
  if shader3d == nil then
    local G = love.graphics
    local phone = G.getRendererInfo() == "OpenGL ES"
    local source = "#define TAPS " .. (phone and 6 or 12) .. "\n" .. SHADER_3D
    local newer = phone and G.getSupported().glsl3
    local ok, made = pcall(G.newShader, (newer and "#pragma language glsl3\n" or "") .. source)
    if not ok and newer then ok, made = pcall(G.newShader, source) end
    shader3d = ok and made or false
    if not ok then V.warn("this device can't draw the fog in 3D", made) end
  end
  return shader3d or nil
end
function M.ready3d() return getShader3d() ~= nil end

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
-- the same, also while a 3D view we have no fog for is drawing the world
local whereabouts
function M.whereabouts() return whereabouts end

local lastKey
-- unseen: only remember what the player sees; no fog will be drawn
function M.look(next_, unseen)
  if not M.enabled() then
    scene, whereabouts = nil, nil
    return false
  end
  scene, whereabouts = next_, next_
  if not scene then return false end
  V.scenes.update()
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
  if unseen then scene = nil end
  return scene ~= nil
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
  return V.memory.has(V.memory.grid(home.id, home.w, home.h), x - home.ox, y - home.oy)
end

function M.clearedPixel(px, py)
  return M.cleared(math.floor((px + CELL / 2) / CELL), math.floor((py + CELL / 2) / CELL))
end

-- Somebody the story has brought in stays in sight even over the fog: a
-- trainer who has spotted you, a character walking on in a scene.
local shown = setmetatable({}, { __mode = "k" })
function M.show(who) if who then shown[who] = true end end
function M.hides(who, px, py)
  if shown[who] or V.scenes.lift() > 0.4 then return false end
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
function M.mask() return mask end
function M.stale() mask.version = nil end -- (a building came up)

-- Bring the mask up to date for a view `vw` x `vh` world pixels, whose top
-- left corner is at (camX, camY). Called before the world is drawn: changing
-- canvas in the middle of it would undo Free Roam's smooth scrolling.
-- solid: a 3D view, where what is past a room's walls may be drawn too.
function M.prepare(camX, camY, vw, vh, solid)
  if not scene then return end
  local x0, y0 = math.floor(camX / CELL), math.floor(camY / CELL)
  local cw, ch = math.ceil(vw / CELL) + 1, math.ceil(vh / CELL) + 1
  local fits = mask.canvas and mask.w >= cw and mask.h >= ch
    and mask.w <= cw + 4 * MARGIN and mask.h <= ch + 4 * MARGIN
  local covers = fits and mask.around == scene.around and x0 >= mask.x and y0 >= mask.y
    and x0 + cw <= mask.x + mask.w and y0 + ch <= mask.y + mask.h
  local room = scene.room and not solid or false
  if covers and mask.version == V.memory.version and mask.room == room then return end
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
  mask.around, mask.version, mask.room = scene.around, V.memory.version, room
  local pad = V.memory.PAD
  G.push("all")
  G.reset()
  G.setCanvas(mask.canvas)
  if room then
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
  sh:send("lift", V.scenes.lift())
  G.setColor(1, 1, 1, 1)
  G.setBlendMode("alpha", "alphamultiply")
  G.draw(mask.canvas, ox + (mask.x * CELL - camX) * sx, oy + (mask.y * CELL - camY) * sy,
    0, CELL * sx, CELL * sy)
  G.pop()
end

-- The fog over `picture`, a world drawn in 3D, as a new picture: `picture` is left
-- as it was. depth: what it was drawn with, or nil; lens: see lib/view3d.
local over
function M.drawOver(picture, depth, lens)
  local sh = getShader3d()
  if not (scene and sh) then return picture end
  -- as far as the view reaches over the floor, and some: high things show from
  -- farther south, low ground from farther north
  local function floor(q)
    return q / math.max(0.05, lens.along + q * lens.up * lens.bend)
  end
  local north, south = floor(-lens.middle * lens.tall) - 4, floor((1 - lens.middle) * lens.tall) + 6
  local half = lens.wide / 2 * (1 - north * lens.up * lens.bend) + 2
  M.prepare((lens.x - half) * CELL, (lens.y + north / lens.stretch) * CELL,
    2 * half * CELL, (south - north) / lens.stretch * CELL, true)

  local G = love.graphics
  local w, h, dpi = picture:getWidth(), picture:getHeight(), picture:getDPIScale()
  if not over or over:getWidth() ~= w or over:getHeight() ~= h or over:getDPIScale() ~= dpi then
    if over then over:release() end
    over = G.newCanvas(w, h, { dpiscale = dpi })
  end
  over:setFilter(picture:getFilter())
  G.push("all")
  G.reset()
  G.setCanvas(over)
  G.setShader(sh)
  sh:send("deep", depth ~= nil)
  if depth then sh:send("depths", depth) end
  local grained = depth or picture
  sh:send("grain", { 1 / grained:getPixelWidth(), 1 / grained:getPixelHeight() })
  sh:send("mask", mask.canvas)
  sh:send("size", { mask.w, mask.h })
  sh:send("origin", { mask.x, mask.y })
  sh:send("player", { scene.px / CELL + 0.5, scene.py / CELL + 0.5 })
  sh:send("clear", scene.clear + 0.5)
  sh:send("lens", { lens.along, lens.up, lens.bend, lens.depth })
  sh:send("frame", { lens.x, lens.y, lens.wide, lens.tall })
  sh:send("middle", lens.middle)
  sh:send("stretch", lens.stretch)
  sh:send("spot", { lens.vw, lens.vh, lens.spot or -1, 0 })
  local home = scene.maps[1]
  sh:send("room", scene.room or false)
  sh:send("small", home.w <= 19 and home.h <= 13)
  sh:send("walls", { home.w, home.h })
  sh:send("flipped", lens.flipped or false)
  sh:send("fog", scene.dark and DARK or FOG)
  sh:send("drift", (love.timer.getTime() * 0.06) % 512)
  sh:send("lift", V.scenes.lift())
  G.setBlendMode("replace", "premultiplied")
  G.draw(picture)
  G.pop()
  return over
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
