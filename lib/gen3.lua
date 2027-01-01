-- HAZY MEMORY / gen3: Ruby, Sapphire, Emerald, FireRed and LeafGreen.
--
-- The field is drawn in full colour. Flat, the fog goes over the finished
-- picture (nobody it touches is in sight); with TILT on it goes over the
-- ground alone, which is sloped afterwards, and the people stand on top.

local V = ...
local M = {}
local CELL = 16

local function session()
  local Runtime = V.engine("src.core.game3.runtime")
  return Runtime and Runtime.getSession and Runtime.getSession() or nil
end

function M.install(anchor)
  local FieldView = require("src.core.game3.field_view")
  local FieldEffects = require("src.core.game3.field_effects")
  local Objects = require("src.core.game3.objects")
  local Player = require("src.core.game3.player")
  local Map = require("src.core.game3.map")
  local Connections = require("src.core.game3.connections")
  local Ghosts = require("src.core.game3.ghosts")
  M.anchorModule = FieldView
  if anchor(FieldView) then return end
  local live = FieldView.hazyMemory

  local function sceneOf(game, id)
    local def = game.data and game.data.maps and game.data.maps[id]
    if not (def and def.midLayout and Player.px) then return nil end
    local flash = FieldView.flashRadius and FieldView.flashRadius()
    local w, h = Connections.sizeOf(def)
    local maps = { { id = id, w = w, h = h, ox = 0, oy = 0, def = def } }
    for _, nb in ipairs(Map.world or {}) do
      if nb.id ~= id then
        local nw, nh = Connections.sizeOf(nb.def)
        maps[#maps + 1] = { id = nb.id, w = nw, h = nh, ox = nb.ox, oy = nb.oy, def = nb.def }
      end
    end
    return { mapId = id, maps = maps, px = Player.px, py = Player.py,
      room = tonumber(def.mapType) == 8,
      lit = flash and math.max(1, math.floor(flash / CELL + 0.5)) }
  end

  local hiding, cam = false, { x = 0, y = 0 }

  live.V.view3d.install(live, {
    scene = function(ctx)
      local s = session()
      if FieldView.hideActors or not s then return nil end -- (the credits)
      return sceneOf(ctx.game, Map.current or s.map)
    end,
    hide = function(on) hiding = on end,
    spot = function() return FieldView.flashRadius and FieldView.flashRadius() end,
  })

  local late = false
  live.hooks = function()
    if late then return end
    late = true -- after every mod's own wraps: theirs add the actors ours takes out

    -- a trainer who walks up is no scene (lib/scenes)
    local Sight = V.engine("src.core.game3.trainer_sight")
    for _, name in ipairs({ "engage", "engagePair" }) do
      local engage = Sight and Sight[name]
      if type(engage) == "function" then
        Sight[name] = function(...)
          live.V.scenes.trainer()
          return engage(...)
        end
      end
    end

    local draw = FieldView.draw
    FieldView.draw = function(game, w, h, opts)
      opts = opts or {}
      local fog, on = live.V.fog, false
      if opts.prepareOnly then -- a 3D view is about to draw the world (lib/view3d)
        fog.look(nil)
        return draw(game, w, h, opts)
      end
      if FieldView.hideActors or live.V.view3d.foreign() then
        fog.look(nil) -- the credits, or a piece of somebody's 3D view
      elseif opts.actorsOnly then
        on = fog.scene() ~= nil -- the ground pass has just looked
      else
        on = live.V.try("scene", function()
          local s = session()
          if not fog.look(s and sceneOf(game, Map.current or s.map)) then return false end
          cam.x = Player.px + CELL / 2 - w / 2 + (FieldView.cameraPanX or 0)
          cam.y = Player.py + CELL / 2 - h / 2 + (FieldView.cameraPanY or 0)
          fog.prepare(cam.x, cam.y, w, h)
          return true
        end) or false
      end
      local was = hiding
      hiding = on
      local ok, err = pcall(draw, game, w, h, opts)
      hiding = was
      if not ok then error(err, 0) end
      if not on or opts.actorsOnly then return end
      live.V.view3d.drewFlat()
      live.V.try("draw", function()
        local lit
        local flash = FieldView.flashRadius and FieldView.flashRadius()
        if flash then -- a dark cave is black past this circle: no fog over it
          lit = { (cam.x + w / 2) / CELL, (cam.y + h / 2) / CELL, flash / CELL }
        end
        fog.prepare(cam.x, cam.y, w, h) -- (nothing to do, unless a scene moved the camera)
        fog.draw(cam.x, cam.y, 0, 0, 1, 1, { lit = lit })
      end)
    end

    -- the camera this very frame was drawn from (a shop counter moves it)
    local drawBehind = FieldEffects.drawBehind
    FieldEffects.drawBehind = function(x, y, ...)
      if hiding and x and y then cam.x, cam.y = x, y end
      return drawBehind(x, y, ...)
    end

    -- everybody and everything that is about to be drawn, other mods' too
    local collectActors = FieldEffects.collectActors
    FieldEffects.collectActors = function(actors, ...)
      collectActors(actors, ...)
      if not hiding then return end
      live.V.try("hide", function()
        local fog, n = live.V.fog, 0
        for i = 1, #actors do
          local a = actors[i]
          local eo = a.eventObject
          if eo and eo.scriptBusy then fog.show(eo) end
          local out = a.kind ~= "player" and a.x and a.y
            and fog.hides(eo or a, eo and eo.px and not a.ghost and eo.px or a.x,
              eo and eo.py and not a.ghost and eo.py or a.y)
          if not out then
            n = n + 1
            actors[n] = a
          end
        end
        for i = #actors, n + 1, -1 do actors[i] = nil end
      end)
    end

    -- their shadows, reflections and grass
    local forDraw = Objects.forDraw
    local kept = {}
    Objects.forDraw = function(...)
      local list = forDraw(...)
      if not hiding then return list end
      return live.V.try("hide", function()
        for i = #kept, 1, -1 do kept[i] = nil end
        for _, eo in ipairs(list) do
          if eo.scriptBusy then live.V.fog.show(eo) end
          if not live.V.fog.hides(eo, eo.px or (eo.cellX or 0) * CELL, eo.py or (eo.cellY or 0) * CELL) then
            kept[#kept + 1] = eo
          end
        end
        return kept
      end) or list
    end

    -- and those on the maps joined to this one
    local ghostsForDraw = Ghosts.forDraw
    local keptThere = {}
    Ghosts.forDraw = function(id, ...)
      local list = ghostsForDraw(id, ...)
      if not (hiding and list) then return list end
      return live.V.try("hide ghosts", function()
        local at
        for _, nb in ipairs(Map.world or {}) do if nb.id == id then at = nb end end
        if not at then return list end
        local out = keptThere[id] or {}
        keptThere[id] = out
        for i = #out, 1, -1 do out[i] = nil end
        for _, eo in ipairs(list) do
          if not live.V.fog.hides(eo, (eo.px or (eo.cellX or 0) * CELL) + at.ox * CELL,
            (eo.py or (eo.cellY or 0) * CELL) + at.oy * CELL) then
            out[#out + 1] = eo
          end
        end
        return out
      end) or list
    end
  end
end

-- is a scene on? (see lib/scenes)
function M.watch()
  local Map, Player = V.engine("src.core.game3.map"), V.engine("src.core.game3.player")
  local Objects, View = V.engine("src.core.game3.objects"), V.engine("src.core.game3.field_view")
  local Space = V.engine("src.core.game3.scripting.space")
  if not (session() and Player and Player.px and Objects) then return nil end
  local vm = Space and Space.vm
  local out = { key = Map and Map.current or session().map, x = Player.px / CELL, y = Player.py / CELL,
    script = vm ~= nil and vm:isRunning() == true }
  if not out.script then return out end
  local Stack = V.engine("src.ui.game3.stack")
  -- (a shop moves the camera too, to make room for its list)
  out.camera = View ~= nil and math.abs(View.cameraPanX or 0) + math.abs(View.cameraPanY or 0) > 3 * CELL
    and not (Stack and Stack.top and Stack.top())
  out.actors = {}
  for _, id in ipairs(Objects._order or {}) do
    local eo = Objects._byId and Objects._byId[id]
    if eo and not eo.foreignMap then
      out.actors[#out.actors + 1] = { eo, (eo.px or (eo.cellX or 0) * CELL) / CELL, (eo.py or (eo.cellY or 0) * CELL) / CELL }
    end
  end
  return out
end

function M.place()
  local game, s = V.mod.game, session()
  local Map, Player = V.engine("src.core.game3.map"), V.engine("src.core.game3.player")
  local Connections = V.engine("src.core.game3.connections")
  if not (game and s and Map and Player and Connections) then return nil end
  local id = Map.current or s.map
  local def = game.data and game.data.maps and game.data.maps[id]
  if not (def and def.midLayout and Player.px) then return nil end
  local w, h = Connections.sizeOf(def)
  return { id = id, w = w, h = h, def = def, x = Player.px / CELL, y = Player.py / CELL,
    facing = Player.facing }
end

function M.state()
  local game = V.mod.game
  if not (game and game.phase == "field" and session()) then return nil end
  local Battle = V.engine("src.core.game3.battle")
  if Battle and Battle.isActive and Battle.isActive() then return nil end
  local Stack = V.engine("src.ui.game3.stack")
  local StartMenu = V.engine("src.ui.game3.start_menu")
  local top = Stack and Stack.top and Stack.top()
  if top then
    local mod = type(top) == "table" and (top.mod or top)
    return StartMenu and StartMenu.open and mod == StartMenu and "start" or nil
  end
  local Field = V.engine("src.core.game3.field")
  if Field and Field.isLocked and Field.isLocked() then return nil end
  local Message = V.engine("src.ui.game3.message")
  if Message and Message.isOpen and Message.isOpen() then return nil end
  local Transition = V.engine("src.core.game3.battle_transition")
  if Transition and Transition.isActive and Transition.isActive() then return nil end
  -- the name of a place slides in at the top left
  local Sign = V.engine("src.ui.game3.map_name_popup")
  if Sign and Sign.isActive and Sign.isActive() and V.option("corner", "topleft") == "topleft" then return nil end
  return "world"
end

return M
