-- HAZY MEMORY / terrain: a whole map as one small picture, in the game's own
-- colours, for the mini-map.
--
-- Adapted from Kanto Gear by AverageConsumer (adapters/native_map.lua and
-- adapters/gen3/map.lua), MIT License: see THIRD_PARTY_NOTICES.md. Kanto Gear
-- draws its geometry straight to the screen at each size; here it is drawn once
-- into a canvas with mipmaps, so it stays smooth at mini-map size.

local V = ...
local M = {}
local TILE = 8

-- a Gen 1 map, from the game's own tile atlas; its colours as a palette when
-- the atlas is still in four shades
local function gen1(place)
  local PaletteFX = V.engine("src.render.PaletteFX")
  local GbcPalette = V.engine("src.render.GbcPalette")
  local map, source = place.map, place.map.renderer
  local texture = source and (source.baseImage or source.image)
  if not (texture and source.quads and map.blockAt and map.tileset) then return nil end
  local function key()
    return table.concat({ tostring(texture), tostring(source.quads), tostring(PaletteFX.mode),
      tostring(PaletteFX.customRamp), tostring(PaletteFX.darkWorld and PaletteFX.darkWorld()) }, ":")
  end
  return key(), function(G)
    local batch = G.newSpriteBatch(texture, place.w * place.h * 4, "static")
    for ty = 0, place.h * 2 - 1 do
      for tx = 0, place.w * 2 - 1 do
        local id = map:blockAt(math.floor(tx / 4), math.floor(ty / 4))
        local block = map.tileset.blocks[id + 1]
        if block then
          local cell = (ty % 4) * 4 + tx % 4
          local aliases = source.aliasMap and source.aliasMap[id]
          local quad = source.quads[aliases and aliases[cell] or block[cell + 1]]
          if quad then batch:add(quad, tx * TILE, ty * TILE) end
        end
      end
    end
    local function paint() G.draw(batch) end
    if source.gbcAtlas or source.trueColor then
      paint()
    else
      local ow = V.mod.game.overworld
      local name = ow.paletteNameFor and ow:paletteNameFor(map)
      local colors = PaletteFX.pal(V.mod.game.data, name) or PaletteFX.GRAYS
      GbcPalette.withRaw(PaletteFX.effectiveColors(colors), paint)
    end
    batch:release()
  end
end

-- a Gen 2 map: the game already keeps the whole of it as one picture
local function gen2()
  local image = V.mod.game.world.mapImage
  if not image then return nil end
  return tostring(image), function(G) G.draw(image) end
end

-- a Gen 3 map, from the game's metatile atlas: the ground, then what is over it
local function gen3(place)
  local Tileset = V.engine("src.core.game3.tileset_native")
  local layout = place.def.midLayout
  local atlas = Tileset and Tileset.get(place.def.pair or layout.pair)
  if not (atlas and atlas.image) then return nil end
  local key = table.concat({ tostring(layout), tostring(layout._revision), tostring(atlas.image) }, ":")
  return key, function(G)
    local under = G.newSpriteBatch(atlas.image, place.w * place.h, "static")
    local over = atlas.layered and atlas.overImage
      and G.newSpriteBatch(atlas.overImage, place.w * place.h, "static")
    for y = 0, place.h - 1 do
      for x = 0, place.w - 1 do
        local mid = layout:midAt(x, y)
        if mid and Tileset.hasMid(atlas, mid) then
          local slot = Tileset.slotFor(atlas, mid)
          under:add(Tileset.quad(atlas, slot), x * 16, y * 16)
          if over then over:add(Tileset.overQuad(atlas, slot), x * 16, y * 16) end
        end
      end
    end
    G.draw(under)
    under:release()
    if over then
      G.draw(over)
      over:release()
    end
  end
end

-- ------- Gen 4 and 5: the land itself, seen from straight above
--
-- One picture for each square of 32 x 32 tiles, drawn once from the game's own
-- models. They are the ones it has up already, or is about to need.

local ABOVE = [[
#ifdef VERTEX
uniform vec3 offset;
uniform vec2 turn;
vec4 position(mat4 transform_projection, vec4 p) {
  vec3 w = vec3(dot(p.xz, turn), p.y, dot(p.xz, vec2(-turn.y, turn.x))) + offset;
  vec4 clip = transform_projection * vec4(w.x, w.z, 0.0, 1.0);
  clip.z = -w.y / 2048.0 * clip.w;
  return clip;
}
#endif
#ifdef PIXEL
uniform highp vec4 fieldUV;
vec4 effect(vec4 color, Image tex, vec2 uv, vec2 px) {
  vec4 c = Texel(tex, VaryingTexCoord.xy * fieldUV.xy + fieldUV.zw) * color;
  if (c.a < 0.02) discard;
  return c;
}
#endif
]]
local above, white
local SQUARE, KEPT = 256, 24
local pictures, order = {}, {}

function M.release()
  for _, hit in pairs(pictures) do if hit.canvas then hit.canvas:release() end end
  pictures, order = {}, {}
  if above then above:release() end
  if white then white:release() end
  above, white = nil, nil
end

local function look(G, scene, square)
  local cell = square.cell
  -- the land and what stands on it: Gen 4's, or Gen 5's list with the land first
  local land = V.arm.land and V.arm.land(scene, square)
  if land then
    local props = {}
    for i = 2, #land do props[i - 1] = land[i] end
    land = land[1] and { parts = land[1].parts, props = props } or { parts = {}, props = {} }
  elseif V.arm.land then return nil
  else land = scene:land(cell) end
  above = above or G.newShader(ABOVE)
  if not white then
    local data = love.image.newImageData(1, 1)
    data:setPixel(0, 0, 1, 1, 1, 1)
    white = G.newImage(data)
  end
  local ok, canvas = pcall(G.newCanvas, SQUARE, SQUARE, { dpiscale = 1, mipmaps = "manual" })
  if not ok then canvas = G.newCanvas(SQUARE, SQUARE, { dpiscale = 1 }) end
  canvas:setFilter("linear", "linear")
  G.push("all")
  G.reset()
  G.setCanvas({ canvas, depth = true })
  G.clear(0, 0, 0, 0, 0, 1)
  G.setShader(above)
  G.scale(SQUARE / 512)
  local function paint(parts, x, y, z, solid, angle)
    above:send("turn", { math.cos(angle or 0), math.sin(angle or 0) })
    above:send("offset", { 256 + x, y, 256 + z })
    for _, part in ipairs(parts) do
      if part.mesh and part.alpha > 0 and (part.alpha >= 1 and not part.blended) == solid then
        local mat = type(part.material) == "table" and part.material or {}
        above:send("fieldUV", mat.fieldUV or mat.ownUV or { 1, 1, 0, 0 })
        local bare = not part.mesh:getTexture()
        if bare then part.mesh:setTexture(white) end
        G.setColor(1, 1, 1, part.alpha)
        G.draw(part.mesh)
        if bare then part.mesh:setTexture() end
      end
    end
  end
  for pass = 1, 2 do
    G.setDepthMode("lequal", pass == 1)
    paint(land.parts, 0, 0, 0, pass == 1)
    for _, prop in ipairs(land.props) do
      if not (prop.wind or prop.smoke) then paint(prop.parts, prop.x, prop.y, prop.z, pass == 1, prop.angle) end
    end
  end
  G.pop()
  if ok then
    canvas:generateMipmaps()
    canvas:setMipmapFilter("linear")
  end
  return canvas
end

-- the picture of this square, or nil: nothing is there, or it is not its turn
function M.square(scene, square)
  local hit = pictures[square.id]
  if hit and hit.cell == square.cell then return hit.canvas or nil end
  if hit then return nil end
  if not square.cell then return nil end
  local frame = love.timer.getTime()
  if M.madeAt and frame - M.madeAt < 0.03 then return nil end -- (one a frame)
  local G = love.graphics
  local canvas = V.try("square", look, G, scene, square)
  M.madeAt = love.timer.getTime()
  pictures[square.id] = { cell = square.cell, canvas = canvas or false }
  order[#order + 1] = square.id
  if #order > KEPT then
    local old = pictures[table.remove(order, 1)]
    if old and old.canvas then old.canvas:release() end
    for id, p in pairs(pictures) do if p == old then pictures[id] = nil end end
  end
  return canvas
end

local READ = { gen1, gen2, gen3 }
local canvas, canvasKey, madeAt = nil, nil, 0

-- the picture of this map, 16 pixels to a cell, or nil
function M.of(place)
  local key, paint = READ[V.generation](place)
  if not key then return nil end
  key = place.id .. "|" .. key
  -- a tile changed (a door, a cut tree) is caught within two seconds
  local now = love.timer.getTime()
  if canvas and canvasKey == key and now - madeAt < 2 then return canvas end
  local G = love.graphics
  local w, h = place.w * 16, place.h * 16
  local limit = G.getSystemLimits().texturesize
  local shrink = math.min(1, limit / w, limit / h)
  w, h = math.ceil(w * shrink), math.ceil(h * shrink)
  if not canvas or canvas:getWidth() ~= w or canvas:getHeight() ~= h then
    if canvas then canvas:release() end
    -- (an old phone may not make mipmaps of a picture this shape: do without)
    local ok, made = pcall(G.newCanvas, w, h, { dpiscale = 1, mipmaps = "auto" })
    canvas = ok and made or G.newCanvas(w, h, { dpiscale = 1 })
    canvas:setFilter("linear", "nearest")
    if ok then canvas:setMipmapFilter("linear") end
  end
  G.push("all")
  G.reset()
  G.setCanvas(canvas)
  G.clear(0, 0, 0, 0)
  G.scale(shrink, shrink)
  paint(G)
  G.pop()
  canvasKey, madeAt = key, now
  return canvas
end

return M
