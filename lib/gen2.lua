-- HAZY MEMORY / gen2: Gold, Silver and Crystal.
--
-- The world is drawn in full colour: the ground first, then everybody on it.
-- The fog goes on between the two, so with TILT on it lies on the slope with
-- the ground.

local V = ...
local M = {}
local CELL = 16

function M.install(anchor)
  local World = require("src.world.gen2.World")
  local Palettes = require("src.world.gen2.Palettes")
  M.anchorModule = World
  if anchor(World) then return end
  local live = World.hazyMemory

  local function sceneOf(w)
    local def, player = w.map and w.map.def, w.player
    if not (def and player and player.px) then return nil end
    local maps = { { id = w.map.id, w = def.width * 2, h = def.height * 2, ox = 0, oy = 0,
      def = def, map = w.map } }
    for _, nb in ipairs(w.neighbors or {}) do
      local d = w.maps[nb.id]
      if d then
        maps[#maps + 1] = { id = nb.id, w = d.width * 2, h = d.height * 2,
          ox = nb.ox / CELL, oy = nb.oy / CELL, def = d, map = live.V.arm.mapOf(w, nb.id, d) }
      end
    end
    return { mapId = w.map.id, maps = maps, px = player.px, py = player.py,
      dark = Palettes.isDarkness and Palettes.isDarkness(def, w:hour(), w.flashUsed),
      room = def.environment == "INDOOR" or def.environment == "GATE" }
  end

  local seen, held = false, false

  live.V.view3d.install(live, {
    scene = function(ctx) return ctx.state and sceneOf(ctx.state) end,
    hide = function(on) seen = on end,
  })

  local function cover(w, s, opts)
    if not live.V.fog.scene() then return end
    live.V.try("draw", live.V.fog.draw, w.camera.x, w.camera.y, 0, 0, s, s, opts)
  end

  local drawGround = World.drawGround
  function World:drawGround(s, ...)
    seen = live.V.try("scene", function()
      if not live.V.fog.look(sceneOf(self)) then return false end
      live.V.fog.prepare(self.camera.x, self.camera.y, self.viewW, self.viewH)
      return true
    end) or false
    drawGround(self, s, ...)
    if not held then cover(self, s) end
  end

  -- a fade swaps the picture's own colours one for one; the fog is not one
  -- of them, so it goes on after, faded by hand
  local drawFadeRemap = World.drawFadeRemap
  function World:drawFadeRemap(s, ...)
    held = true
    local ok, drawn = pcall(drawFadeRemap, self, s, ...)
    held = false
    if not ok then error(drawn, 0) end
    if drawn then
      local row = World.fadeRampRow(self.fade, self.fadeLevel)
      cover(self, s, { fade = live.V.fog.fadeOf(row and World.fadeRampByte(row)) })
    end
    return drawn
  end

  -- everybody the fog hides, through the engine's own sprite filter
  local people, filtered, before = false, false, nil
  local drawPeople = World.drawPeople
  function World:drawPeople(...)
    if people or not seen then return drawPeople(self, ...) end
    live.V.view3d.people((select(2, ...)))
    people = true
    local ok, err = pcall(drawPeople, self, ...)
    people = false
    if filtered then self.spriteFilter, filtered, before = before, false, nil end
    if not ok then error(err, 0) end
  end

  local flyHides = World.flyHides
  function World:flyHides(...)
    if people and not filtered then
      live.V.try("hide", function()
        local fog, hidden = live.V.fog, {}
        fog.show(self.emote and self.emote.entity)
        for _, e in ipairs(self.npcs or {}) do
          if e.px and fog.hides(e, e.px, e.py) then hidden[e] = true end
        end
        for _, g in ipairs(self.ghosts or {}) do
          local e = g.npc
          if e and e.px and fog.hides(e, e.px + g.ox, e.py + g.oy) then hidden[e] = true end
        end
        local own = self.spriteFilter
        before, filtered = own, true
        self.spriteFilter = function(e) return not hidden[e] and (not own or own(e)) end
      end)
    end
    return flyHides(self, ...)
  end
end

-- the engine keeps only a picture of a connected map; its tiles are read
-- from a map object of our own
local others = {}
function M.mapOf(w, id, def)
  local hit = others[id]
  if hit and hit.def == def then return hit end
  local Map = require("src.world.gen2.Map")
  local tileset = w.tilesets and w.tilesets[def.tileset]
  if not tileset then return nil end
  others[id] = Map.new(def, tileset)
  return others[id]
end

-- is a scene on? (see lib/scenes)
function M.watch()
  local game = V.mod.game
  local w = game and game.world
  local p = w and w.player
  if not (p and p.px and w.map) then return nil end
  local out = { key = w.map.id, x = p.px / CELL, y = p.py / CELL,
    script = type(w.scriptRunning) == "function" and w:scriptRunning() == true }
  if not out.script then return out end
  out.actors = {}
  for i, e in ipairs(w.npcs or {}) do
    if e.px then out.actors[#out.actors + 1] = { e, e.px / CELL, e.py / CELL } end
  end
  return out
end

function M.place()
  local game = V.mod.game
  local w = game and game.world
  local def, p = w and w.map and w.map.def, w and w.player
  if not (def and p and p.px) then return nil end
  return { id = w.map.id, w = def.width * 2, h = def.height * 2, def = def, map = w.map,
    x = p.px / CELL, y = p.py / CELL, facing = p.facing }
end

function M.state()
  local game = V.mod.game
  local w = game and game.world
  if not (w and w.map) then return nil end
  local top = game.stack and game.stack:top()
  if top and top ~= w then return top.screenId == "Gen2StartMenu" and "start" or nil end
  if game.phase ~= "play" then return nil end
  if type(w.busy) == "function" and w:busy() then return nil end
  return "world"
end

return M
