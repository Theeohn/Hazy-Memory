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
-- As in its camera.lua, mesh.lua, light.glsl and room.glsl (1.12.3 to 1.13.2): lengths in
-- map cells, "tall" the cells from the top of the picture to the bottom.

local TILT = math.rad(90 - 48.68)
local ALONG, UP = math.cos(TILT), math.sin(TILT) -- what a cell of floor, of height, measures on screen
local FOCAL = 2 * math.tan(math.rad(16.18 / 2))
local PERSPECTIVE, ORIGINAL = 1, 2 -- its levels (3, HGSS: as ORIGINAL, from higher up)
local FIELD_DEPTH, ROOM_DEPTH = 0.018, 0.025 -- light.glsl's, and room.glsl's

-- Silph Co's offices, seen from steeper up; their tileset by each name it has had
local OFFICES = { building__silph_co = true, building__rom_082d4ecc = true, building__rom_082d4eac = true }
-- and the harbours' quays: rooms to the game, but it shows them as it does the outdoors
local QUAYS = { general__vermilion_city = true, general__rom_082d4b24 = true, general__rom_082d4b04 = true }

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
  local pair = tostring(layout.pair or def.pair)
  local inside = kind == 8 and not QUAYS[pair] or kind == 9
  local w, h = layout.trueWidth or layout.width, layout.trueHeight or layout.height
  -- a small room is drawn from farther back, for its near edge to fit
  if inside and ctx.level == PERSPECTIVE and w <= 19 and h <= 13 and w <= tall * aspect then
    tall = math.max(tall, (w + 0.5) / aspect + (h - 1) * 0.5 * UP * FOCAL)
  end
  local along = ALONG
  if inside and ctx.level ~= PERSPECTIVE and OFFICES[pair] then
    along = ctx.level == ORIGINAL and 1 or 14 / 16
  end
  local mx, my = 0, 0
  if not ctx.transition then mx, my = between() end
  return { along = along, up = UP, stretch = 1, depth = FIELD_DEPTH, tall = tall, wide = tall * aspect,
    bend = ctx.level == PERSPECTIVE and FOCAL / tall or 0,
    middle = (ctx.level == PERSPECTIVE or ctx.level == ORIGINAL) and 0.5 or 0.554,
    x = (ctx.cam.x + ctx.vw / 2) / CELL + mx, y = (ctx.cam.y + ctx.vh / 2) / CELL + 0.23 + my }
end

-- Crystal: which rooms it shows whole, how far back it stands and how deep it makes a
-- room's floor go by the map, and have changed with its versions. So its lens is not
-- worked out but measured: it hands the engine a function that puts whoever stands on
-- a pixel of the map in their place on the screen (World:drawPeople's billboard), and
-- two places far to the north, where there is nobody and nothing, are enough to tell.
local FAR = { -2048, -4096 }
local measured -- this frame's

local function measure(ctx, billboard)
  local G = love.graphics
  -- it draws in the screen's own pixels, and is measured in the picture's units
  local dot = G.transformPoint(1, 0) - G.transformPoint(0, 0)
  if not (dot > 0) then return nil end
  local left, top = math.floor(-ctx.cam.x), math.floor(-ctx.cam.y)
  local function look(y)
    local fx, fy, sx, sy, cell = left, y + top, nil, nil, nil
    billboard(fx, fy, function()
      local px, py = G.transformPoint(fx, fy)
      sx, sy, cell = px / dot, py / dot, (G.transformPoint(fx + 1024, fy) - px) / dot / 1024 * CELL
    end)
    if not (cell and cell > 0) then return nil end
    -- where on the floor from the middle of the view, and what a cell measures there
    return (sy - ctx.height / 2) / cell / ALONG, cell, (sx - ctx.width / 2) / cell
  end
  local z1, cell1, x1 = look(FAR[1])
  local z2, cell2 = look(FAR[2])
  if not (z1 and z2) or z1 <= z2 then return nil end
  local stretch = (z1 - z2) * CELL / (FAR[1] - FAR[2])
  local bent = (1 / cell2 - 1 / cell1) / (z1 - z2) -- (farther away is smaller)
  local cell = 1 / (1 / cell1 + z1 * bent)
  if not (cell > 0 and cell < math.huge and stretch > 0.5 and stretch < 2) then return nil end
  return { tall = ctx.height / cell, bend = math.max(0, bent * cell / UP), stretch = stretch,
    x = -x1, y = FAR[1] / CELL - z1 / stretch }
end

local function crystalLens(ctx, scene)
  local map = scene.maps[1]
  local shape = ctx.height / ctx.width
  local lens = measured
  if not lens then -- nobody is drawn at all: as near as can be told from the map
    local whole = scene.room and map.w <= 12 and map.h <= 12
    lens = { tall = ctx.vh / CELL, x = (ctx.cam.x + ctx.vw / 2) / CELL, y = (ctx.cam.y + ctx.vh / 2) / CELL,
      stretch = scene.room and 1 / ALONG or 1 }
    if whole then
      lens.tall = math.max(8, map.h * lens.stretch + 2, (map.w + 1.6) * shape)
      lens.x, lens.y = map.w / 2, map.h / 2
    end
    lens.bend = ctx.level == PERSPECTIVE and FOCAL / lens.tall or 0
  end
  lens.along, lens.up, lens.middle, lens.wide = ALONG, UP, 0.5, lens.tall / shape
  return lens
end

-- ------- the depth it drew with
--
-- Papermon draws on a depth canvas that can be read back, and we note which. In
-- Crystal's dark caves, and on the plainest phones, it asks LOVE for one that can't:
-- that one is swapped for our own, just as deep, and kept from being thrown away
-- before we have read it. (Its map of the shadows asks for one too, and keeps it: it is
-- told from the picture by its size.)

local spare, refused
local function readable(canvas)
  local w, h, dpi = canvas:getWidth(), canvas:getHeight(), canvas:getDPIScale()
  if spare and spare:getWidth() == w and spare:getHeight() == h and spare:getDPIScale() == dpi then return spare end
  local size = w .. "x" .. h .. "@" .. dpi
  if refused == size then return nil end
  if spare then spare:release() end
  local ok, made = pcall(love.graphics.newCanvas, w, h, { format = "depth24", readable = true, dpiscale = dpi })
  spare = ok and made or nil
  refused = not spare and size or nil
  return spare
end

-- gives the picture, its depth, and the scale that depth is in
local function watched(ctx, draw, ...)
  local G, found, ours, scale = love.graphics, nil, false, nil
  local setCanvas, discard, setShader = G.setCanvas, G.discard, G.setShader
  function G.setCanvas(target, ...)
    if type(target) == "table" then
      local depth = target.depthstencil
      if type(depth) == "userdata" then
        if depth:isReadable() then found, ours, scale = depth, false, FIELD_DEPTH end
      elseif V.generation == 2 and target.depth == true and type(target[1]) == "userdata"
        and math.abs(target[1]:getWidth() - ctx.width) < 1 and math.abs(target[1]:getHeight() - ctx.height) < 1 then
        local own = readable(target[1])
        if own then
          found, ours, scale = own, true, nil
          return setCanvas({ target[1], depthstencil = own })
        end
      end
    end
    return setCanvas(target, ...)
  end
  -- (the first shader it draws there with says which of its two scales it is in)
  function G.setShader(shader, ...)
    if ours and not scale and shader then
      scale = shader:hasUniform("sunSlope") and FIELD_DEPTH or ROOM_DEPTH
    end
    return setShader(shader, ...)
  end
  if discard then
    function G.discard(color, depth, ...)
      if ours and depth then return end
      return discard(color, depth, ...)
    end
  end
  local ok, picture = pcall(draw, ...)
  G.setCanvas, G.discard, G.setShader = setCanvas, discard, setShader
  if not ok then error(picture, 0) end
  return picture, found, scale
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
local frame  -- and what it was handed, while the fog waits for it
local flat   -- it gave up on 3D this frame and had the engine draw its flat world

function M.foreign() return inside ~= nil and inside ~= PAPERMON end
function M.drewFlat() flat = inside ~= nil end

-- Gen 2: people are about to be drawn, each put in place by `billboard`
function M.people(billboard)
  if frame and inside == PAPERMON and billboard then
    measured = V.try("lens", measure, frame, billboard)
  end
end

local last = {} -- Papermon hands an unchanged picture back as it is, without drawing

-- arm.scene(ctx) -> what lib/fog calls a scene; arm.hide(on): keep people out of sight
function M.around(arm, drawWorld, id, ctx)
  local ours = id == PAPERMON and V.fog.ready3d()
  local on = V.try("scene 3d", function() return V.fog.look(arm.scene(ctx), not ours) end) and ours
  arm.hide(on or false)
  local was = inside
  inside, flat = id, false
  frame, measured = on and ctx or nil, nil
  local ok, picture, depth, scale
  if on then ok, picture, depth, scale = pcall(watched, ctx, heldBack, drawWorld, id, ctx)
  else ok, picture = pcall(drawWorld, id, ctx) end
  inside, frame = was, nil
  arm.hide(false)
  if not ok then error(picture, 0) end
  if not on or not picture or flat then
    last.picture, last.depth, last.scale = nil, nil, nil
    if on and picture and V.generation == 3 then V.try("wipe", wipes, picture, ctx) end
    return picture
  end
  if not depth and last.picture == picture then depth, scale = last.depth, last.scale end
  last.picture, last.depth, last.scale = picture, depth, scale
  return V.try("draw 3d", function()
    local scene = V.fog.scene()
    local lens = V.generation == 2 and crystalLens(ctx, scene) or fieldLens(ctx, scene)
    lens.depth = scale or FIELD_DEPTH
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
