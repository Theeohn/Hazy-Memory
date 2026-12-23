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
