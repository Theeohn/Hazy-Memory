-- HAZY MEMORY / view3d: the worlds other mods draw themselves.
--
-- A 3D view is a render pipeline: the engine hands it the frame through
-- Pipelines.drawWorld and gets back a finished picture. Whatever the view, what
-- the player walks past is remembered there as anywhere else.
--
-- Papermon (github.com/Nexhas28/papermon) gets the fog too. It is laid over the
-- picture Papermon hands back, by the depth Papermon drew it with: that says how
-- far away each pixel is, and with Papermon's own lens that is a place on the map.
-- So a tree stands in the fog or out of it by the tile it grows on, not by where
-- on the screen its top happens to be. Nothing of Papermon's is changed, and its
-- picture is only read: the fog goes on a canvas of our own.

local V = ...
local M = {}
local CELL = 16
local PAPERMON = "papermon:hd"

-- ------- Papermon's lens
--
-- As in its camera.lua, mesh.lua, light.glsl and room.glsl (1.12.3 to 1.12.10): lengths in
-- map cells, "tall" the cells from the top of the picture to the bottom.

local TILT = math.rad(90 - 48.68)
local ALONG, UP = math.cos(TILT), math.sin(TILT) -- what a cell of floor, of height, measures on screen
local FOCAL = 2 * math.tan(math.rad(16.18 / 2))
local PERSPECTIVE, ORIGINAL = 1, 2 -- its levels (3, HGSS: as ORIGINAL, from higher up)
local FIELD_DEPTH, ROOM_DEPTH = 0.018, 0.025

-- Silph Co's offices, seen from steeper up; their tileset by each name it has had
local OFFICES = { building__silph_co = true, building__rom_082d4ecc = true, building__rom_082d4eac = true }

-- A phone with a fast screen draws between the game's own steps, and Papermon
-- moves its camera along with it.
local function between()
  if love.graphics.getRendererInfo() ~= "OpenGL ES" then return 0, 0 end
  local Player = V.engine("src.core.game3.player")
  local Cap, Rate = V.engine("src.core.FrameCap"), V.engine("src.core.RefreshRate")
  local Step = V.engine("src.core.FixedStep")
  local cap = Cap and Cap.current
  local hz = Rate and Rate.hz and Rate.hz() or cap
  if not hz or hz < 90 or cap and cap > 0 and cap < 90 then return 0, 0 end
  local p, frames = Player, Player and Player.stepFrames
  local part = Step and Step.accum and Step.STEP and Step.STEP > 0 and Step.accum / Step.STEP or 0
  if part <= 0 or not (p and p.moving) or p.jumping or p.jumpArc or p.surfHopping or p.dismounting or p.spinning
    or not (frames == 16 or frames == 8 or frames == 4 or frames == 2)
    or not (p.progress and p.progress >= 0 and p.progress < frames)
    or not (p.cellX and p.cellY and p.targetX and p.targetY) then
    return 0, 0
  end
  local dx, dy, speed = p.targetX - p.cellX, p.targetY - p.cellY, CELL / frames
  if math.abs(dx) + math.abs(dy) ~= 1 or p.px ~= p.cellX * CELL + dx * p.progress * speed
    or p.py ~= p.cellY * CELL + dy * p.progress * speed then
    return 0, 0
  end
  part = math.min(part, 1) * speed / CELL
  return dx * part, dy * part
end

local function fieldLens(ctx, scene)
  local map = scene.maps[1]
  local def, layout = map.def, map.def.midLayout
  local aspect = ctx.width / ctx.height
  local tall = math.max(ctx.vh, ctx.vw / aspect) / CELL
  local kind = tonumber(def.mapType)
  local inside = kind == 8 or kind == 9
  local w, h = layout.trueWidth or layout.width, layout.trueHeight or layout.height
  -- a small room is drawn from farther back, for its near edge to fit
  if inside and ctx.level == PERSPECTIVE and w <= 19 and h <= 13 and w <= tall * aspect then
    tall = math.max(tall, (w + 0.5) / aspect + (h - 1) * 0.5 * UP * FOCAL)
  end
  local along = ALONG
  if inside and ctx.level ~= PERSPECTIVE and OFFICES[tostring(layout.pair or def.pair)] then
    along = ctx.level == ORIGINAL and 1 or 14 / 16
  end
  local mx, my = 0, 0
  if not ctx.transition then mx, my = between() end
  return { along = along, up = UP, depth = FIELD_DEPTH, tall = tall, wide = tall * aspect,
    bend = ctx.level == PERSPECTIVE and FOCAL / tall or 0,
    middle = (ctx.level == PERSPECTIVE or ctx.level == ORIGINAL) and 0.5 or 0.554,
    x = (ctx.cam.x + ctx.vw / 2) / CELL + mx, y = (ctx.cam.y + ctx.vh / 2) / CELL + 0.23 + my }
end

-- Crystal: Route 29 follows the player, the bedroom is shown whole
local function crystalLens(ctx, scene)
  local map = scene.maps[1]
  local shape = ctx.height / ctx.width
  local tall, x, y = ctx.vh / CELL, (ctx.cam.x + ctx.vw / 2) / CELL, (ctx.cam.y + ctx.vh / 2) / CELL
  if scene.room then tall, x, y = math.max(map.h + 0.6, (map.w + 1.6) * shape), map.w / 2, map.h / 2 end
  return { along = ALONG, up = UP, depth = ROOM_DEPTH, tall = tall, wide = tall / shape,
    bend = ctx.level == PERSPECTIVE and FOCAL / tall or 0, middle = 0.5, x = x, y = y }
end

-- ------- the depth it drew with
--
-- Papermon draws on a depth canvas that can be read back, and we note which. For
-- Crystal it asks LOVE for one that can't: that one is swapped for our own, just
-- as deep, and kept from being thrown away before we have read it.

local spare
local function readable(canvas)
  local w, h, dpi = canvas:getWidth(), canvas:getHeight(), canvas:getDPIScale()
  if spare and spare:getWidth() == w and spare:getHeight() == h and spare:getDPIScale() == dpi then return spare end
  if spare then spare:release() end
  local ok, made = pcall(love.graphics.newCanvas, w, h, { format = "depth24", readable = true, dpiscale = dpi })
  spare = ok and made or nil
  return spare
end

local function watched(draw, ...)
  local G, found, ours = love.graphics, nil, false
  local setCanvas, discard = G.setCanvas, G.discard
  function G.setCanvas(target, ...)
    if type(target) == "table" then
      local depth = target.depthstencil
      if type(depth) == "userdata" then
        if depth:isReadable() then found = depth end
      elseif V.generation == 2 and target.depth == true and type(target[1]) == "userdata" then
        local own = readable(target[1])
        if own then
          found, ours = own, true
          return setCanvas({ target[1], depthstencil = own })
        end
      end
    end
    return setCanvas(target, ...)
  end
  if discard then
    function G.discard(color, depth, ...)
      if ours and depth then return end
      return discard(color, depth, ...)
    end
  end
  local ok, picture = pcall(draw, ...)
  G.setCanvas, G.discard = setCanvas, discard
  if not ok then error(picture, 0) end
  return picture, found
end

-- ------- a battle's wipe
--
-- Papermon draws a wipe on its picture, and the fog would go over it. So that it
-- wipes the fog away as well, it is held back while Papermon draws, and drawn once
-- the fog is on: by newer engines themselves, for the others here.

local function nothing() return false end
local function heldBack(draw, ...)
  local Transition, Fade = V.engine("src.core.game3.battle_transition"), V.engine("src.ui.game3.fade")
  if V.generation ~= 3 or not (Transition and Fade) then return draw(...) end
  local battle, doors = Transition.drawWorld, Fade.drawWorldWipe
  Transition.drawWorld, Fade.drawWorldWipe = nothing, nothing
  local ok, picture = pcall(draw, ...)
  Transition.drawWorld, Fade.drawWorldWipe = battle, doors
  if not ok then error(picture, 0) end
  return picture
end

local wipe
local function wipes(out, ctx)
  local Transition, Fade = V.engine("src.core.game3.battle_transition"), V.engine("src.ui.game3.fade")
  if not (Transition and Fade) then return end
  local fighting = ctx.transition and not Transition.needsField and Transition.isActive()
  local closing = Fade.barnDoorWipeActive and Fade.barnDoorWipeActive()
  if not (fighting or closing) then return end
  local G, w, h = love.graphics, ctx.vw, ctx.vh
  local ow, oh = out:getDimensions()
  G.push("all")
  G.reset()
  if fighting then
    if not wipe or wipe:getWidth() ~= w or wipe:getHeight() ~= h then
      if wipe then wipe:release() end
      wipe = G.newCanvas(w, h, { dpiscale = 1 })
      wipe:setFilter("nearest", "nearest")
    end
    G.setCanvas(wipe)
    G.clear(0, 0, 0, 0)
    local fx = Transition._fx
    if fx and fx.def and fx.def.redraw then G.draw(out, 0, 0, 0, w / ow, h / oh) end
    if Transition.drawWorld(wipe, w, h) then
      G.setCanvas(out)
      G.setBlendMode("alpha", "premultiplied")
      G.draw(wipe, 0, 0, 0, ow / w, oh / h)
    end
  end
  if closing then
    G.setCanvas(out)
    G.setBlendMode("alpha")
    G.scale(ow / 240, oh / 160)
    Fade.drawWorldWipe(240, 160)
  end
  G.pop()
end

-- ------- in between the engine and the view

local inside -- the view drawing right now
local flat   -- it gave up on 3D this frame and had the engine draw its flat world

function M.foreign() return inside ~= nil and inside ~= PAPERMON end
function M.drewFlat() flat = inside ~= nil end

local last = {} -- Papermon hands an unchanged picture back as it is, without drawing

-- arm.scene(ctx) -> what lib/fog calls a scene; arm.hide(on): keep people out of sight
function M.around(arm, drawWorld, id, ctx)
  local ours = id == PAPERMON and V.fog.ready3d()
  local on = V.try("scene 3d", function() return V.fog.look(arm.scene(ctx), not ours) end) and ours
  arm.hide(on or false)
  local was = inside
  inside, flat = id, false
  local ok, picture, depth
  if on then ok, picture, depth = pcall(watched, heldBack, drawWorld, id, ctx)
  else ok, picture = pcall(drawWorld, id, ctx) end
  inside = was
  arm.hide(false)
  if not ok then error(picture, 0) end
  if not on or not picture or flat then
    last.picture, last.depth = nil, nil
    if on and picture and V.generation == 3 then V.try("wipe", wipes, picture, ctx) end
    return picture
  end
  if not depth and last.picture == picture then depth = last.depth end
  last.picture, last.depth = picture, depth
  return V.try("draw 3d", function()
    local scene = V.fog.scene()
    local lens = V.generation == 2 and crystalLens(ctx, scene) or fieldLens(ctx, scene)
    local Renderer = V.engine("src.render.Renderer")
    lens.flipped = Renderer and Renderer.mirrorsWorldOverride and Renderer.mirrorsWorldOverride() or false
    lens.spot, lens.vw, lens.vh = arm.spot and arm.spot(), ctx.vw, ctx.vh
    local out = V.fog.drawOver(picture, depth, lens)
    if V.generation == 3 then wipes(out, ctx) end
    return out
  end) or picture
end

function M.install(live, arm)
  local Pipelines = require("src.render.Pipelines")
  live.arm3d = arm
  local drawWorld = Pipelines.drawWorld
  Pipelines.drawWorld = function(id, ctx, ...)
    return live.V.view3d.around(live.arm3d, drawWorld, id, ctx, ...)
  end
end

return M
