-- HAZY MEMORY / gen4: HeartGold and SoulSilver.
--
-- The field is a real 3D scene with the people standing in it as flat pictures.
-- The game keeps the depth of every pixel it drew (to ink the outlines), so the
-- fog can go over the finished picture: each pixel is traced back to the tile
-- it stands on. Nothing of the game's own picture is changed where it is clear,
-- and people are either in sight, untouched, or not drawn at all.
--
-- Towns and routes lie on one grid, so there is no "current map" here: what is
-- remembered is kept by the game's own squares of 32 x 32 tiles.
--   "W:21,12"            a square of Johto and Kanto
--   "ILEX_FOREST:0,1"    a square of a cave, a forest, a room
--
-- Every hook into the engine goes through `patch`, and is out again when the
-- game ends: this generation's games come and go without a restart.

local V = ...
local M = {}
local CELL, SIDE = 16, 32

-- ------- hooks

local alive, undo = true, {}
local function patch(owner, key, fn)
  local original = owner and owner[key]
  if type(original) ~= "function" then error("the engine has no " .. key, 0) end
  local own = function(...)
    if not alive then return original(...) end
    return fn(original, ...)
  end
  owner[key] = own
  undo[#undo + 1] = function() if owner[key] == own then owner[key] = original end end
end

-- ------- where we are

local function named(map)
  local Ids = V.engine("src.mods.gen4.Ids")
  local ok, name = pcall(function() return Ids.map(map) end)
  return ok and name or "MAP_" .. tostring(map)
end

-- (Diamond Digging's tunnels are its own, in every game)
local function elsewhere(map)
  local dig = V.other("diamond_digging")
  local ground = dig and type(dig.exports) == "table" and dig.exports.ground
  return type(ground) == "table" and type(ground.ours) == "function" and ground.ours(map) or false
end

local function rows() return V.engine("src.core.game4.Maps") end

-- the square at (cx, cz) as the rest of the mod knows a map, or nil
local squares = setmetatable({}, { __mode = "k" }) -- [world] = { [map] = { [key] = square } }
local function square(world, map, cx, cz)
  local outside = (rows()[map] or {}).matrix == 0
  local of = squares[world] or {}
  squares[world] = of
  local mine = outside and "W" or map
  local list = of[mine] or {}
  of[mine] = list
  local key = cx .. "," .. cz
  local hit = list[key]
  if hit ~= nil then return hit or nil end
  if cx < 0 or cz < 0 then return nil end
  local cell = world:renderCell(map, cx * SIDE, cz * SIDE)
  if not outside and not cell then
    list[key] = false
    return nil
  end
  hit = { id = (outside and "W" or named(cell.map)) .. ":" .. key, w = SIDE, h = SIDE,
    ox = cx * SIDE, oy = cz * SIDE, cx = cx, cz = cz, cell = cell, def = cell or list }
  list[key] = hit
  return hit
end

-- for the exports: the square and the place in it of a tile of a map
function M.locate(mapId, x, y)
  local game = V.mod.game
  local world = game and game.world
  if not world then return nil end
  local Ids, map = V.engine("src.mods.gen4.Ids"), tonumber(mapId)
  if not map then
    for id in pairs(rows()) do
      if type(id) == "number" and named(id) == mapId then map = id break end
    end
  end
  if not (map and Ids and rows()[map]) then return nil end
  local at = square(world, map, math.floor(x / SIDE), math.floor(y / SIDE))
  if at then return at.id, at.w, at.h, x - at.ox, y - at.oy end
end

-- ------- the fog over a picture with a depth

local SHADER = [[
varying highp vec2 spread;
#ifdef VERTEX
vec4 position(mat4 transform_projection, vec4 vertex_position) {
  spread = VertexTexCoord.xy;
  return transform_projection * vertex_position;
}
#endif
#ifdef PIXEL
// a phone's own default is too coarse to place a tile (and effect() below is
// declared at that default, so it keeps it)
#if defined(GL_ES) && defined(GL_FRAGMENT_PRECISION_HIGH)
precision highp float;
#endif
extern Image depths;     // polygon, depth in two bytes, drawn at all
extern Image mask;
extern Image black;      // red: a dark cave or gym shows nothing here
extern bool dark;
extern Image colors;     // the picture the game drew
extern bool walled;
extern bool deep;        // is there a depth to read?
extern bool room;
extern bool people;      // is somebody in sight who stands in the fog?
extern highp vec2 size;    // the mask, in tiles
extern highp vec2 origin;  // its top left tile
extern highp vec2 player;
extern highp float clear;
extern highp vec4 cam;     // sine, cosine, one over the distance, the ground's height
extern highp vec2 planes;  // near and far
extern highp vec4 frame;   // the picture, in units of the field
extern highp vec2 eye;     // what the camera looks at, in tiles
extern highp vec2 turn;
extern highp vec2 grain;   // one of the game's pixels
extern vec3 fog;
extern highp float drift;
extern float lift;         // a scene is on: how far the fog has made way
]] .. V.fog.NOISE .. [[
// from the camera's own axes to the tiles of the map
highp vec2 tile(highp vec2 at) {
  return eye + vec2(at.x * turn.y + at.y * turn.x, at.y * turn.y - at.x * turn.x) / 16.0;
}
highp vec2 flat_(highp vec2 s) { // the level ground seen there
  highp float over = max(0.06, cam.x + s.y * cam.z * cam.y);
  highp float z = (s.y - s.y * cam.z * cam.w * cam.x + cam.w * cam.y) / over;
  return tile(vec2(s.x * (1.0 - (z * cam.y + cam.w * cam.x) * cam.z), z));
}
// where a pixel stands: the tile, how high over the ground, and whether anything
// was drawn there at all
highp vec4 place(highp vec2 uv) {
  highp vec2 s = (uv - 0.5) * frame.xy;
  if (deep) {
    vec4 c = Texel(depths, uv);
    if (c.a > 0.5) {
      highp float z = (floor(c.g * 255.0 + 0.5) * 256.0 + floor(c.b * 255.0 + 0.5) + 0.5) / 65535.0 * 2.0 - 1.0;
      highp float q = 1.0, d = -z * 1024.0;
      if (cam.z > 0.0) {
        highp float n = planes.x, f = planes.y;
        q = 2.0 * f * n * cam.z / max(0.000001, (f + n) - z * (f - n));
        d = (1.0 - q) / cam.z;
      }
      s *= q;
      return vec4(tile(vec2(s.x, s.y * cam.x + d * cam.y)), d * cam.x - s.y * cam.y - cam.w, 1.0);
    }
  }
  return vec4(flat_(s), 0.0, 0.0);
}
vec4 known(highp vec2 cell) {
  highp vec2 at = (cell - origin) / size;
  if (at.x < 0.0 || at.y < 0.0 || at.x > 1.0 || at.y > 1.0) return vec4(0.0, 0.0, 0.0, 1.0);
  return Texel(mask, at);
}
float covered(highp vec2 uv) {
  highp vec4 at = place(uv);
  if (room && at.w < 0.5) return 0.0; // the nothing round a room is no fog
  return smoothstep(clear, clear + 0.8, distance(at.xy, player)) * (1.0 - smoothstep(0.0, 0.5, known(at.xy).r));
}
float stands(highp vec2 cell) {
  return step(0.5 / 255.0, known(origin + floor(cell - origin) + 0.5).g);
}
float building(highp vec2 uv) {
  highp vec4 at = place(uv);
  float on = stands(at.xy);
  if (at.z > 20.0) { // the eaves reach out over the tiles beside it
    on = max(on, max(stands(at.xy - vec2(0.6, 0.0)), stands(at.xy + vec2(0.6, 0.0))));
    on = max(on, max(stands(at.xy - vec2(0.0, 0.6)), stands(at.xy + vec2(0.0, 0.6))));
  }
  return on * at.w;
}
mediump vec4 effect(mediump vec4 color, Image under, mediump vec2 tc, mediump vec2 sc) {
  highp vec2 uv = spread;
  vec4 c = Texel(depths, uv);
  // A person the fog hides is not drawn. One who is, is somebody the story has
  // brought in: they stand before it.
  if (people && c.a > 0.5 && c.r < 0.002) return vec4(0.0);
  // round a room there is only black, some of it drawn
  if (walled && dot(Texel(colors, uv).rgb, vec3(1.0)) < 0.02) return vec4(0.0);
  if (dark && Texel(black, uv).r > 0.5) return vec4(0.0);
  float a = covered(uv) * 0.4
    + 0.15 * (covered(uv + vec2(grain.x, 0.0)) + covered(uv - vec2(grain.x, 0.0))
            + covered(uv + vec2(0.0, grain.y)) + covered(uv - vec2(0.0, grain.y)));
  a *= 1.0 - lift;
  if (a <= 0.0) return vec4(0.0);
  float shape = 0.0;
  if (!room) {
    highp vec2 reach = 8.0 / frame.xy;
    for (int i = 0; i < TAPS; i++) {
      float round_ = float(i) * 2.39996, far_ = sqrt((float(i) + 0.5) / float(TAPS));
      shape += building(uv + far_ * reach * vec2(cos(round_), sin(round_)));
    }
    shape = smoothstep(0.0, 1.0, shape / float(TAPS));
  }
  // the shades drift over the floor alone, or they would draw the trees in it
  float n = drifting(flat_((uv - 0.5) * frame.xy), drift);
  return vec4(fog * (0.90 + 0.20 * n) * (1.0 - 0.24 * shape), a);
}
#endif
]]
SHADER = SHADER:gsub("flat_", "level"):gsub("round_", "angle"):gsub("far_", "along")

local shader
local function program()
  if shader == nil then
    local G = love.graphics
    local phone = G.getRendererInfo() == "OpenGL ES"
    local source = "#define TAPS " .. (phone and 6 or 12) .. "\n" .. SHADER
    local newer = phone and G.getSupported().glsl3
    local ok, made = pcall(G.newShader, (newer and "#pragma language glsl3\n" or "") .. source)
    if not ok and newer then ok, made = pcall(G.newShader, source) end
    shader = ok and made or false
    if not ok then V.warn("this device can't draw the fog", made) end
  end
  return shader or nil
end

-- ------- buildings: the props of the land that are as big as one

local BUILDING = { wide = 3, tall = 2.3, tower = 2.2, towerTall = 4, most = 20 } -- tiles

local boxes = setmetatable({}, { __mode = "k" })
local function box(parts)
  local hit = boxes[parts]
  if hit == nil then
    local x0, y0, z0, x1, y1, z1 = 1e9, 1e9, 1e9, -1e9, -1e9, -1e9
    for _, part in ipairs(parts) do
      for i = 1, part.mesh:getVertexCount() do
        local x, y, z = part.mesh:getVertex(i)
        x0, y0, z0 = math.min(x0, x), math.min(y0, y), math.min(z0, z)
        x1, y1, z1 = math.max(x1, x), math.max(y1, y), math.max(z1, z)
      end
    end
    local w, h, d = (x1 - x0) / CELL, (y1 - y0) / CELL, (z1 - z0) / CELL
    local narrow = math.min(w, d)
    hit = math.max(w, d) < BUILDING.most
      and (narrow >= BUILDING.wide and h >= BUILDING.tall or narrow >= BUILDING.tower and h >= BUILDING.towerTall)
      and { x0 / CELL, z0 / CELL, x1 / CELL, z1 / CELL } or false
    boxes[parts] = hit
  end
  return hit
end

local standing = {}                                -- [square's id] = { [cell] = 1 }
local noted = setmetatable({}, { __mode = "k" })   -- [the game's square] = true
local function note(world, map, cell, land)
  if noted[cell] then return end
  noted[cell] = true
  if (rows()[map] or {}).matrix ~= 0 then return end -- (only out of doors)
  local changed = {}
  for _, prop in ipairs(land.props) do
    local b = not prop.wind and box(prop.parts)
    if b then
      local x, z = cell.cx * SIDE + SIDE / 2 + prop.x / CELL, cell.cz * SIDE + SIDE / 2 + prop.z / CELL
      -- (a tile the wall only just reaches into is not built on)
      for ty = math.floor(z + b[2] + 0.3), math.ceil(z + b[4] - 0.3) - 1 do
        for tx = math.floor(x + b[1] + 0.3), math.ceil(x + b[3] - 0.3) - 1 do
          local at = square(world, map, math.floor(tx / SIDE), math.floor(ty / SIDE))
          if at then
            local set = changed[at.id]
            if not set then
              set = {}
              for k, v in pairs(standing[at.id] or {}) do set[k] = v end
              changed[at.id] = set
            end
            set[(ty - at.oy) * SIDE + tx - at.ox] = 1
          end
        end
      end
    end
  end
  for id, set in pairs(changed) do standing[id] = set end
  if next(changed) then M.changed = true end
end
function M.buildings(map) return standing[map.id] end

-- ------- a frame

local now                 -- what is known of the frame being drawn
local reach = { -24, -24, 24, 24 } -- how far the last one saw round the player, in tiles

-- the far plane the game is about to draw with. It is not told anywhere, so it is
-- worked out as src/core/game4/Scene.lua does, and set: what we trace back with
-- is then always what was drawn with.
local function farOf(scene, map, lens)
  local Maps, v = rows(), scene.view
  local base = Maps.cameras[scene.world:camera(map)] or {}
  local camera = scene.passage and scene.passage:camera(base) or base
  local back = camera.far or 1200
  if not lens or v.inv <= 0 then return back end
  local leans = lens.angle > 0 or lens.inv < lens.own * 0.999
  if leans then back = math.max(back, 1 / v.inv + lens.ahead * v.cos + 256) end
  if scene.world:surroundings(map) then
    local zoom, down = scene.zoom or 1, (scene.spanY or 384) / 384
    local north = math.max(9 * math.max(1, 1 / zoom) * (base.reach or 1) * down, lens.ahead / 16)
    local deeper = math.min(96, (v.y + 52) / 16 * (v.cos + north * 16 * v.inv) / v.sin)
    back = math.max(back, 1 / v.inv + (north + deeper) * 16 * v.cos + 256)
  end
  return back
end

-- the tiles in view, as far as it is worth looking
local function bounds(scene, px, pz)
  local w, h, v = scene.spanX or 512, scene.spanY or 384, scene.view
  local x0, z0, x1, z1 = px - 8, pz - 8, px + 8, pz + 8
  for _, c in ipairs({ { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } }) do
    local sx, sy = 256 + (c[1] - 0.5) * w, 192 + (c[2] - 0.5) * h
    local x, z = scene:unproject(sx, sy, v.ground)
    if not x or math.abs(z / CELL - pz) > 64 then
      x, z = v.x + (c[1] * 2 - 1) * 64 * CELL, v.z + (c[2] * 2 - 1) * 64 * CELL
    end
    x, z = x / CELL, z / CELL
    x0, z0 = math.min(x0, math.max(x, px - 72)), math.min(z0, math.max(z, pz - 72))
    x1, z1 = math.max(x1, math.min(x, px + 72)), math.max(z1, math.min(z, pz + 72))
  end
  return x0 - 3, z0 - 6, x1 + 3, z1 + 8 -- high things show from farther south, low ground from farther north
end

-- lib/fog's description of the world: every square in reach
local function sceneOf(game, map, x, z)
  local world, maps = game.world, {}
  local row = rows()[map]
  if not row then return nil end
  local hx, hz = math.floor((x * CELL + 8) / CELL / SIDE), math.floor((z * CELL + 8) / CELL / SIDE)
  local home = square(world, map, hx, hz)
  if not home then return nil end
  maps[1] = home
  for cz = math.floor((z + reach[2]) / SIDE), math.floor((z + reach[4]) / SIDE) do
    for cx = math.floor((x + reach[1]) / SIDE), math.floor((x + reach[3]) / SIDE) do
      local at = (cx ~= hx or cz ~= hz) and square(world, map, cx, cz)
      if at then maps[#maps + 1] = at end
    end
  end
  return { mapId = named(map), maps = maps, px = x * CELL, py = z * CELL, room = row.indoors or row.kind == 4 }
end

local function cover(scene)
  local fog, v, done = V.fog, scene.view, now.finish
  local s, sh = fog.scene(), program()
  if not (s and sh and v) then return end
  local px, pz = s.px / CELL, s.py / CELL
  local x0, z0, x1, z1 = bounds(scene, px, pz)
  reach = { x0 - px - 4, z0 - pz - 4, x1 - px + 4, z1 - pz + 4 }
  if M.changed then
    M.changed = false
    fog.stale()
  end
  fog.prepare(x0 * CELL, z0 * CELL, (x1 - x0) * CELL, (z1 - z0) * CELL, true)
  local mask = fog.mask()
  if not mask.canvas then return end
  local G, w, h = love.graphics, scene.spanX or 512, scene.spanY or 384
  local ids = done and scene.targets and scene.targets[2]
  local deep = ids ~= nil and now.far ~= nil
  local picture = ids or mask.canvas
  G.push("all")
  G.setShader(sh)
  G.setDepthMode()
  sh:send("depths", picture)
  sh:send("mask", mask.canvas)
  sh:send("colors", deep and scene.targets[1] or mask.canvas)
  sh:send("walled", deep and s.room or false)
  sh:send("size", { mask.w, mask.h })
  sh:send("origin", { mask.x, mask.y })
  sh:send("player", { px + 0.5, pz + 0.5 })
  sh:send("clear", s.clear + 0.5)
  sh:send("deep", deep)
  sh:send("people", deep and now.people == true)
  sh:send("dark", done and done.dark and scene.foggy ~= nil or false)
  sh:send("black", scene.foggy and scene.foggy[3] or mask.canvas)
  sh:send("room", s.room or false)
  sh:send("cam", { v.sin, v.cos, v.inv, v.ground - v.y })
  sh:send("planes", { v.near, now.far or 1200 })
  sh:send("frame", { w / v.scale, h / (v.scale * v.tall), 0, 0 })
  sh:send("eye", { v.x / CELL, v.z / CELL })
  sh:send("turn", { -v.rz, v.rx })
  sh:send("grain", { 2 / w, 2 / h })
  sh:send("fog", v.dark and { 0, 0, 0 } or fog.FOG) -- (an unlit cave here is black)
  sh:send("drift", (love.timer.getTime() * 0.06) % 512)
  sh:send("lift", V.scenes.lift())
  G.setColor(1, 1, 1, 1)
  G.setBlendMode("alpha", "alphamultiply")
  G.draw(picture, (512 - w) / 2, (384 - h) / 2, 0, w / picture:getWidth(), h / picture:getHeight())
  G.pop()
end

function M.install()
  local Scene = require("src.core.game4.Scene")
  local World = require("src.core.game4.World")
  local Shading = require("src.core.game4.field.Shading")
  local Tilt = require("src.core.ds.Tilt")
  local Weather = require("src.core.game4.field.Weather")

  -- one Scene also draws films, the photo album and the wipes before a battle
  local function ours(scene, map)
    local game = V.mod.game
    if not (game and scene == game.scene and game.player and game.player.map == map) then return nil end
    if game.title or game.battle or scene.photo or scene.shot or scene.world ~= game.world then return nil end
    if game.world.legend or elsewhere(map) then return nil end
    return game
  end

  patch(Scene, "draw", function(draw, scene, map, x, z, characters, time, ...)
    local game, hero = ours(scene, map), characters and characters[1]
    if not (game and hero) then
      if scene == (V.mod.game or {}).scene then V.fog.look(nil) end
      return draw(scene, map, x, z, characters, time, ...)
    end
    now = nil
    M.camera = math.abs(x - hero.x) + math.abs(z - hero.z) > 4
    V.try("scene", function()
      local s = sceneOf(game, map, hero.x, hero.z)
      if s and Weather.dark(game.world:weather(map)) then
        s.lit = Weather.light(game.world, game.player, time) >= 3 and 6 or 2
      end
      -- a 3D view of another mod draws the world itself: only remember
      if V.fog.look(s, scene.pass ~= nil) then
        now = { scene = scene, map = map, talks = game.events and game.events.thread ~= nil }
      end
    end)
    local ok, err = pcall(draw, scene, map, x, z, characters, time, ...)
    now = nil
    if not ok then error(err, 0) end
  end)

  patch(Tilt, "lens", function(lens, sin, cos, inv, scale, angle, ...)
    local s, c, near, ahead, before, beside = lens(sin, cos, inv, scale, angle, ...)
    if now and not now.lens then now.lens = { own = inv, angle = angle, inv = near, ahead = ahead } end
    return s, c, near, ahead, before, beside
  end)

  patch(Shading, "bind", function(bind, shading, ...)
    if now and not now.far and now.scene.view then
      local far = V.try("depth", farOf, now.scene, now.map, now.lens)
      if far then
        shading:send("farClip", far)
        now.far = far
      end
    end
    return bind(shading, ...)
  end)

  patch(Shading, "finish", function(finish, G, edges, colors, kind, map, dark, ...)
    finish(G, edges, colors, kind, map, dark, ...)
    if now then now.finish = { dark = dark } end
  end)

  patch(Scene, "land", function(land, scene, cell, ...)
    local made = land(scene, cell, ...)
    if now and cell.cx and cell.map and not noted[cell] then V.try("buildings", note, scene.world, now.map, cell, made) end
    return made
  end)

  -- rain and snow fall in front of the fog
  patch(Scene, "overlay", function(overlay, scene, ...)
    if now and now.scene == scene then V.try("draw", cover, scene) end
    return overlay(scene, ...)
  end)

  -- everybody and everything that is about to be drawn, other mods' too
  local Actors = require("src.core.game4.Actors")
  patch(World, "objects", function(objects, world, ...)
    local list = objects(world, ...)
    M.objects = list
    if not now or now.scene.world ~= world then return list end
    return V.try("hide", function()
      local fog, kept = V.fog, {}
      for _, o in ipairs(list) do
        local at = o.walk or o
        if now.talks and (o.walk or o.emote) then fog.show(o) end
        -- (a lift or a gate is part of the room: the fog itself covers it)
        if Actors.models[o.sprite] or Actors.doors[o.sprite] or not (at.x and at.z) then
          kept[#kept + 1] = o
        elseif not fog.hides(o, at.x * CELL, at.z * CELL) then
          kept[#kept + 1] = o
          if not fog.clearedPixel(at.x * CELL, at.z * CELL) then now.people = true end
        end
      end
      return kept
    end) or list
  end)

  local Menu = require("src.core.game4.FieldMenu")
  patch(Menu, "draw", function(draw, menu, game, ...)
    draw(menu, game, ...)
    V.try("minimap", M.onMenu, menu, game)
  end)

  V.mod.events:on("world.trainer_engaged", function(event)
    if type(event) == "table" and event.npc then V.fog.show(event.npc) end
  end)
  V.mod.events:on("save.writing", function() V.try("save", V.memory.flush) end)
  V.mod.events:on("session.ending", function()
    if not alive then return end
    alive, now = false, nil
    for i = #undo, 1, -1 do undo[i]() end
    if shader then shader:release() end
    V.terrain.release()
  end)
end

-- ------- is a scene on?

function M.watch()
  local game = V.mod.game
  local p = game and game.player
  if not p then return nil end
  local out = { script = game.events ~= nil and game.events.thread ~= nil, key = p.map, x = p.x, y = p.z, camera = M.camera }
  if not out.script then return out end
  out.actors = {}
  for i, o in ipairs(M.objects or {}) do
    local at = o.walk or o
    out.actors[i] = { o.id or o, at.x, at.z }
  end
  return out
end

-- ------- for the mini-map

function M.place()
  local game = V.mod.game
  local p = game and game.player
  if not (p and game.scene and game.world and rows()[p.map]) or elsewhere(p.map) then return nil end
  local hero = game:cast()[1]
  local home = square(game.world, p.map, math.floor((hero.x + 0.5) / SIDE), math.floor((hero.z + 0.5) / SIDE))
  if not home then return nil end
  local place = { id = home.id, w = SIDE, h = SIDE, x = hero.x, y = hero.z, facing = p.dir, parts = {}, doors = {},
    scene = game.scene, map = p.map }
  local far = 17
  local maps = {}
  for cz = math.floor((hero.z - far) / SIDE), math.floor((hero.z + far) / SIDE) do
    for cx = math.floor((hero.x - far) / SIDE), math.floor((hero.x + far) / SIDE) do
      local at = square(game.world, p.map, cx, cz)
      if at then
        place.parts[#place.parts + 1] = at
        if at.cell then maps[at.cell.map] = true end
      end
    end
  end
  for map in pairs(maps) do
    local ok, warps = pcall(game.world.warps, game.world, map)
    for _, w in ipairs(ok and warps or {}) do
      if math.abs(w.x - hero.x) < far and math.abs(w.z - hero.z) < far then
        place.doors[#place.doors + 1] = { x = w.x, y = w.z }
      end
    end
  end
  return place
end

-- The map on the second screen, where the game itself draws the menu: under the
-- field with both screens on, and in its place as the START menu with one. It
-- fills the gap between the trainer card and the buttons of the Y items.
function M.onMenu(menu, game)
  if menu.recomp or menu.panel or menu.saving or not (game.player and game.scene) then return end
  V.minimap.drawIn(174, 45, 27, 2)
end

-- is the field up, for the map over it?
function M.state()
  local game = V.mod.game
  if not (game and game.player and game.scene) or game.title or game.battle or game.menu then return nil end
  local Screens = V.engine("src.mods.DSScreens")
  if Screens and Screens.isOpen and Screens.isOpen(game) then return nil end
  if not game:roaming() or game.motion and game.motion.card then return nil end
  -- the name of a place slides in at the top left
  if (game.areaTimer or 0) > 0 and V.option("corner", "topright") == "topleft" then
    local Maps = rows()
    if Maps.banner and Maps.banner(game.player.map) then return nil end
  end
  return "world"
end

return M
