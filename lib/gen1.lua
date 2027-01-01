-- HAZY MEMORY / gen1: Red, Blue and Yellow.
--
-- The world is drawn in four shades into one canvas and coloured only when
-- that canvas goes to the window, so fog drawn into it would come out in
-- Game Boy shades. It goes on just after the colouring instead: over the flat
-- picture, or (tilted) on the ground's own slope, before the upright sprites.

local V = ...
local M = {}
local CELL = 16

function M.install(anchor)
  local OW = require("src.world.OverworldController")
  local Renderer = require("src.render.Renderer")
  local Tilt = require("src.render.Tilt")
  local WorldMap = require("src.world.Map")
  local PaletteFX = require("src.render.PaletteFX")
  M.anchorModule = OW
  if anchor(OW) then return end
  local live = OW.hazyMemory

  local ready = false      -- a world was drawn this frame, and its fog is due
  local cam = { x = 0, y = 0 }
  local fogCanvas

  local OPEN = { CAVERN = true, FOREST = true, SHIP_PORT = true }
  local function isRoom(def)
    return not (OPEN[def.tileset] or WorldMap.isOutside(def))
  end

  local function sceneOf(ow)
    local def, player = ow.map and ow.map.def, ow.player
    if not (def and player and player.px) then return nil end
    local maps = { { id = ow.map.id, w = def.width * 2, h = def.height * 2, ox = 0, oy = 0,
      def = def, map = ow.map } }
    for _, nb in ipairs(ow.neighbors or {}) do
      local d = nb.map.def
      maps[#maps + 1] = { id = nb.map.id, w = d.width * 2, h = d.height * 2,
        ox = nb.ox / CELL, oy = nb.oy / CELL, def = d, map = nb.map }
    end
    return { mapId = ow.map.id, maps = maps, px = player.px, py = player.py,
      dark = ow.dark, room = isRoom(def) }
  end

  -- a hidden sprite keeps its place in the engine's lists (other mods put
  -- theirs in and take them out again): it just draws nothing this frame
  local muted, nothing = {}, function() end
  local function mute(e)
    muted[#muted + 1] = { e, rawget(e, "draw") }
    e.draw = nothing
  end
  local function unmute()
    for i = #muted, 1, -1 do
      muted[i][1].draw = muted[i][2]
      muted[i] = nil
    end
  end

  local drawWorld = OW.drawWorld
  function OW:drawWorld(...)
    ready = false
    live.V.try("scene", function()
      local fog = live.V.fog
      if not fog.look(sceneOf(self)) then return end
      local vw, vh = Renderer:worldViewSize()
      cam.x, cam.y = self.camera.x, self.camera.y + (self.bgShakeY or 0)
      fog.prepare(cam.x, cam.y, vw, vh)
    end)
    local ok, err = pcall(drawWorld, self, ...)
    unmute()
    if not ok then error(err, 0) end
  end

  -- the last thing drawn on the ground, before anybody stands on it (skipped
  -- when a 3D view draws the world itself: then there is no fog either)
  local drawShipAnim = OW.drawShipAnim
  function OW:drawShipAnim(...)
    drawShipAnim(self, ...)
    local fog = live.V.fog
    if not fog.scene() then return end
    ready = true
    live.V.try("hide", function()
      local seer = self.emote and self.emote.npc
      if seer and self.engaging then live.V.achievements.spotted(seer.cellX, seer.cellY) end
      fog.show(seer)
      for _, e in ipairs(self.entities or {}) do
        if e ~= self.player and e.px and fog.hides(e, e.px, e.py) then mute(e) end
      end
      for _, g in ipairs(self.ghosts or {}) do
        local e = g.npc
        if e and e.px and fog.hides(e, e.px + g.ox, e.py + g.oy) then mute(e) end
      end
    end)
  end

  local function fade()
    local f = OW.warpFade and OW.warpFade()
    return { fade = live.V.fog.fadeOf(f and f:bgp()) }
  end

  local late = false
  live.hooks = function()
    if late then return end
    late = true -- after every mod's own wraps, so ours is the last thing on the picture

    -- Where the world goes on the window is noted from its first blit (Free
    -- Roam blits it in layers, the ground first, nudged for smooth scrolling);
    -- the fog follows when the engine asks for the sprites it replays on top,
    -- which it does as soon as the whole world is down.
    local at
    local blitCanvas = Renderer.blitCanvas
    function Renderer:blitCanvas(canvas, sx, sy, zones, zsx, zsy, bx, by, x, y, w, h, ...)
      if ready and self.worldActive and canvas ~= self.canvas then
        ready = false
        at = { sx, sy, bx, by, x, y, w, h }
      end
      return blitCanvas(self, canvas, sx, sy, zones, zsx, zsy, bx, by, x, y, w, h, ...)
    end

    local spriteRedraws = PaletteFX.spriteRedraws
    function PaletteFX.spriteRedraws(...)
      local a = at
      if a then
        at = nil
        live.V.try("draw", function()
          local G = love.graphics
          G.push("all")
          G.setScissor(a[5], a[6], a[7], a[8])
          live.V.fog.draw(cam.x, cam.y, a[3], a[4], a[1], a[2], fade())
          G.pop()
        end)
      end
      return spriteRedraws(...)
    end

    local drawTiltedWorld = Renderer.drawTiltedWorld
    function Renderer:drawTiltedWorld(zones, sx, sy, ox, oy, target, x, y, w, h)
      if not drawTiltedWorld(self, zones, sx, sy, ox, oy, target, x, y, w, h) then return false end
      if not ready then return true end
      ready = false
      live.V.try("draw tilted", function()
        local G = love.graphics
        local vw, vh = self.worldCanvas:getDimensions()
        if not fogCanvas or fogCanvas:getWidth() ~= vw or fogCanvas:getHeight() ~= vh then
          if fogCanvas then fogCanvas:release() end
          fogCanvas = G.newCanvas(vw, vh, { dpiscale = 1 })
          fogCanvas:setFilter("linear", "linear")
        end
        G.push("all")
        G.reset()
        G.setCanvas(fogCanvas)
        G.clear(0, 0, 0, 0)
        live.V.fog.draw(cam.x, cam.y, 0, 0, 1, 1, fade())
        G.setCanvas(target)
        if w and h and w > 0 and h > 0 then G.setScissor(x, y, w, h) end
        G.translate(ox, oy)
        G.scale(sx, sy or sx)
        G.setBlendMode("alpha", "premultiplied")
        G.setShader(self:tiltShader())
        local mesh = self:tiltMesh()
        mesh:setTexture(fogCanvas)
        mesh:setVertices(Tilt.meshCorners(vw, vh))
        G.draw(mesh)
        G.pop()
      end)
      return true
    end
  end
end

-- ------- what the mini-map asks

-- is a scene on? (see lib/scenes)
function M.watch()
  local game = V.mod.game
  local ow = game and game.overworld
  local p = ow and ow.player
  if not (p and ow.map) then return nil end
  local lock = ow._modScriptLock
  local out = { key = ow.map.id, x = p.px / CELL, y = p.py / CELL, trainer = ow.engaging and true or false,
    script = (ow.runner and ow.runner:isRunning() or #(ow.scriptMoves or {}) > 0
      or lock and lock.isRunning and lock:isRunning()) and not p.ledgeHop or false }
  if not out.script then return out end
  out.actors = {}
  for i, e in ipairs(ow.entities or {}) do
    if e ~= p and e.px then out.actors[#out.actors + 1] = { e, e.px / CELL, e.py / CELL } end
  end
  return out
end

function M.place()
  local game = V.mod.game
  local ow = game and game.overworld
  local def, p = ow and ow.map and ow.map.def, ow and ow.player
  if not (def and p and p.px) then return nil end
  return { id = ow.map.id, w = def.width * 2, h = def.height * 2, def = def, map = ow.map,
    x = p.px / CELL, y = p.py / CELL, facing = p.facing }
end

-- "start": the START menu is up; "world": the player can walk; nil: neither
function M.state()
  local game = V.mod.game
  local top = game and game.stack and game.stack:top()
  if not top then return nil end
  if top == game.overworld then
    local running = top.runner and top.runner.isRunning and top.runner:isRunning()
    return not (top.transitioning or running) and "world" or nil
  end
  if top.screenId == "StartMenu" or top.startCloses then return "start" end
  return nil
end

return M
