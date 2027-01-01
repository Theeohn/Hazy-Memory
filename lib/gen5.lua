-- HAZY MEMORY / gen5: Black and White.
--
-- Unova's field is a 3D scene like Johto's in Gen 4, but it goes straight to the
-- screen: no depth of each pixel is kept to lay the fog by afterwards. So here
-- the fog is part of the program that draws the ground. Every point of it knows
-- which tile it is over, and takes the fog's color where that tile has not been
-- seen yet. The people are drawn by the same program and are left alone in it:
-- they are either in sight, untouched, or not drawn at all.
--
-- What is remembered is kept by squares of 32 x 32 tiles, as the maps are laid out:
--   "W:12,23"       a square of Unova's one big map
--   "M140:1,0"      of another map that several places share
--   "ZONE_27:0,0"   of a house, a gym, a cave of its own
--
-- Every hook into the engine goes through `patch`, and is out again when the
-- game ends: this generation's games come and go without a restart.

local V = ...
local M = {}
local CELL, SIDE = 16, 32
local floor = math.floor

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

local function part(name) return V.engine("src.core.game5." .. name) end

-- ------- where we are

-- (Diamond Digging's tunnels are its own, in every game)
local function elsewhere(map)
  local dig = V.other("diamond_digging")
  local ground = dig and type(dig.exports) == "table" and dig.exports.ground
  return type(ground) == "table" and type(ground.ours) == "function" and ground.ours(map) or false
end

-- bridges, and the round streets of Castelia, have no tiles to walk on
local function railed(p)
  local Rail = part("field.RailCamera")
  return p.rail ~= nil or Rail and Rail.uses and Rail.uses(p) == true or false
end

-- the square at (cx, cz) as the rest of the mod knows a map, or nil
local squares = setmetatable({}, { __mode = "k" }) -- [field] = { [family] = { [key] = square } }
local function square(field, p, cx, cz)
  if cx < 0 or cz < 0 then return nil end
  local zone = field:zone(p.map)
  if not zone then return nil end
  local of = squares[field] or {}
  squares[field] = of
  local family = "ZONE_" .. zone.id
  if zone.matrix.owners then
    local matrix = field.headers.u16(zone.id * 48 + 4)
    family = matrix == 0 and "W" or "M" .. matrix
  end
  local list = of[family] or {}
  of[family] = list
  local key = cx .. "," .. cz
  local index, owner = field:cell(p, cx, cz)
  if not index and not railed(p) then return nil end
  local hit = list[key]
  if not hit then
    hit = { id = family .. ":" .. key, w = SIDE, h = SIDE, ox = cx * SIDE, oy = cz * SIDE, cx = cx, cz = cz, def = {} }
    list[key] = hit
  end
  -- (a story or a season may put other land there)
  if not hit.cell or hit.cell.index ~= index then hit.cell = { index = index } end
  hit.cell.owner = owner or zone.id
  return hit
end

-- for the exports: the square and the place in it of a tile of a map
function M.locate(mapId, x, y)
  local game = V.mod.game
  local field = game and game.field
  local number = tonumber(tostring(mapId):match("^ZONE_(%d+)$") or mapId)
  local map = field and number and field:mapName(number)
  if not map then return nil end
  local ok, at = pcall(square, field, { map = map, season = (game.player or {}).season, services = (game.player or {}).services },
    floor(x / SIDE), floor(y / SIDE))
  if ok and at then return at.id, at.w, at.h, x - at.ox, y - at.oy end
end

-- where the player is, in tiles, between two steps as well
local function whereabouts(field, p, ox, oy)
  local x, y = p.x + (ox or 0), p.y + (oy or 0)
  if p.rail == nil then return x, y end
  local Rails = part("field.Rails")
  if p.map ~= "zone:121" and p.map ~= "zone:137" then
    local wx, _, wz = Rails.world(field, p, x, y, p.rail)
    if wx then return wx - 0.5, wz - 0.5 end
  end
  local sx, sy = Rails.spot(field, p, x, y, p.rail)
  return sx or x, sy or y
end

-- ------- the fog in the program that draws the ground

local HEAD = [[
  varying highp vec3 hazyWorld;   // the tile, and how high over the ground
  varying highp vec3 hazyScreen;
]]
local VERTEX = [[
    hazyWorld = vec3(w.xz / 16.0, w.y);
    w.xz = vec2(dot(w.xz,rightAxis),dot(w.xz,vec2(-rightAxis.y,rightAxis.x)));]]
local VERTEX_END = [[
    hazyScreen = vec3(screen, q);
    vec4 clip = transform_projection * vec4(screen, 0.0, q);]]
local PIXEL = [[
  uniform bool hazy;
  uniform bool hazyRoom;
  uniform Image hazyMask;
  uniform highp vec2 hazySize;    // the mask, in tiles
  uniform highp vec2 hazyOrigin;  // its top left tile
  uniform highp vec2 hazyEye;     // what the camera looks at
  uniform highp vec2 hazyPlayer;
  uniform highp float hazyClear;
  uniform highp vec3 hazyCam;     // sine, cosine, one over the distance
  uniform highp vec2 hazyAxis;
  uniform vec3 hazyColor;
  uniform highp float hazyDrift;
  uniform float hazyLift;         // a scene is on: how far the fog has made way
]] .. V.fog.NOISE:gsub("hash%(", "hazyHash("):gsub("noise%(", "hazyNoise("):gsub("drifting%(", "hazyDrifting(")
  :gsub("vec2", "highp vec2"):gsub("vec3 q", "highp vec3 q"):gsub("= highp vec2%(", "= vec2(")
  :gsub("([%+%-%(,]) highp vec2%(", "%1 vec2("):gsub("%(i highp", "(i") .. [[
  vec4 hazyKnown(highp vec2 cell) {
    highp vec2 at = (cell - hazyOrigin) / hazySize;
    if (at.x < 0.0 || at.y < 0.0 || at.x > 1.0 || at.y > 1.0) return vec4(0.0, 0.0, 0.0, 1.0);
    return Texel(hazyMask, at);
  }
  float hazyStands(highp vec2 cell) {
    return step(0.5 / 255.0, hazyKnown(hazyOrigin + floor(cell - hazyOrigin) + 0.5).g);
  }
  // the level ground seen at a place on the screen: the shades drift over that
  // alone, or they would draw the trees in it
  highp vec2 hazyGround(highp vec2 s) {
    highp float z = s.y / max(0.06, hazyCam.x + s.y * hazyCam.z * hazyCam.y);
    highp vec2 at = vec2(s.x * (1.0 - z * hazyCam.y * hazyCam.z), z);
    return hazyEye + vec2(at.x * hazyAxis.x - at.y * hazyAxis.y, at.x * hazyAxis.y + at.y * hazyAxis.x) / 16.0;
  }
  float hazyCovers(highp vec2 cell) {
    return (1.0 - hazyLift) * smoothstep(hazyClear, hazyClear + 0.8, distance(cell, hazyPlayer))
      * (1.0 - smoothstep(0.0, 0.5, hazyKnown(cell).r));
  }
  vec3 hazyOver(vec3 seen) {
    // round a room there is only black, some of it drawn
    if (hazyRoom && dot(seen, vec3(1.0)) < 0.02) return seen;
    highp vec2 cell = hazyEye + hazyWorld.xy;
    float a = hazyCovers(cell);
    if (a <= 0.0) return seen;
    float shape = 0.0;
    if (!hazyRoom) {
      float wide = hazyWorld.z > 20.0 ? 0.9 : 0.5; // the eaves reach out over the tiles beside it
      for (int i = 0; i < 8; i++) {
        float angle = float(i) * 0.7853982;
        shape += hazyStands(cell + wide * vec2(cos(angle), sin(angle)));
      }
      shape = smoothstep(0.0, 1.0, (shape + 2.0 * hazyStands(cell)) / 8.0);
    }
    float n = hazyDrifting(hazyGround(hazyScreen.xy / hazyScreen.z), hazyDrift);
    return mix(seen, hazyColor * (0.90 + 0.20 * n) * (1.0 - 0.24 * shape), a);
  }
  vec4 effect(vec4 tint, Image tex, vec2 uv, vec2 pixel) {]]
local LAST = [[
    if (hazy && !actor) c.rgb = hazyOver(c.rgb);
    if (lamp > 0.0 && length(view) > lamp) c.rgb = vec3(0.0);]]

local SWAPS = {
  { "varying highp vec2 view;", HEAD .. "varying highp vec2 view;" },
  { "    w.xz = vec2(dot(w.xz,rightAxis),dot(w.xz,vec2(-rightAxis.y,rightAxis.x)));", VERTEX },
  { "    vec4 clip = transform_projection * vec4(screen, 0.0, q);", VERTEX_END },
  { "  vec4 effect(vec4 tint, Image tex, vec2 uv, vec2 pixel) {", PIXEL },
  { "    if (lamp > 0.0 && length(view) > lamp) c.rgb = vec3(0.0);", LAST },
}
local function hazed(code)
  for _, swap in ipairs(SWAPS) do
    local a, b = code:find(swap[1], 1, true)
    if not a then return nil, swap[1] end
    code = code:sub(1, a - 1) .. swap[2] .. code:sub(b + 1)
  end
  return code
end

-- Past the edge of all that is drawn the game leaves the screen empty. Fog is
-- there too, out of doors.
local EMPTY = [[
varying highp vec2 spread;
#ifdef VERTEX
vec4 position(mat4 transform_projection, vec4 p) { spread = p.xy; return transform_projection * p; }
#endif
#ifdef PIXEL
uniform bool actor;
]] .. PIXEL:gsub("  vec4 effect%b() {$", ""):gsub("  vec3 hazyOver%b() %b{}\n", "") .. [[
  vec4 effect(vec4 tint, Image tex, vec2 uv, vec2 pixel) {
    highp vec2 cell = hazyGround(spread);
    float n = hazyDrifting(cell, hazyDrift);
    return vec4(hazyColor * (0.90 + 0.20 * n), hazyCovers(cell));
  }
#endif
]]
EMPTY = EMPTY:gsub("uniform bool actor;\n", ""):gsub("  uniform bool hazy;\n  uniform bool hazyRoom;\n", "")

local backdrop
local function empty()
  if backdrop == nil then
    local ok, made = pcall(love.graphics.newShader, EMPTY)
    backdrop = ok and made or false
    if not ok then V.warn("this device can't draw the fog's edge", made) end
  end
  return backdrop or nil
end

-- ------- buildings: the props of the land that are as big as one

local BUILDING = { wide = 3, tall = 2.3, tower = 2.2, towerTall = 4, most = 24 } -- tiles

local boxes = setmetatable({}, { __mode = "k" })
local function box(parts)
  local hit = boxes[parts]
  if hit == nil then
    local x0, y0, z0, x1, y1, z1 = 1e9, 1e9, 1e9, -1e9, -1e9, -1e9
    for _, piece in ipairs(parts) do
      for i = 1, piece.mesh:getVertexCount() do
        local x, y, z = piece.mesh:getVertex(i)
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

local standing = {} -- [square's id] = { [cell] = 1 }
local function note(field, p, at, block)
  if at.cell.noted then return end
  at.cell.noted = true
  local changed = {}
  for i = 2, #block do -- (the first is the land itself)
    local prop = block[i]
    local b = not (prop.door or prop.smoke) and box(prop.parts)
    if b then
      local c, s = math.cos(prop.angle or 0), math.sin(prop.angle or 0)
      local x, z = at.ox + SIDE / 2 + prop.x / CELL, at.oy + SIDE / 2 + prop.z / CELL
      local x0, z0, x1, z1 = 1e9, 1e9, -1e9, -1e9
      for _, q in ipairs({ { b[1], b[2] }, { b[3], b[2] }, { b[1], b[4] }, { b[3], b[4] } }) do
        local px, pz = q[1] * c + q[2] * s, q[2] * c - q[1] * s
        x0, z0, x1, z1 = math.min(x0, px), math.min(z0, pz), math.max(x1, px), math.max(z1, pz)
      end
      -- (a tile the wall only just reaches into is not built on)
      for ty = floor(z + z0 + 0.3), math.ceil(z + z1 - 0.3) - 1 do
        for tx = floor(x + x0 + 0.3), math.ceil(x + x1 - 0.3) - 1 do
          local on = square(field, p, floor(tx / SIDE), floor(ty / SIDE))
          if on then
            local set = changed[on.id]
            if not set then
              set = {}
              for k, v in pairs(standing[on.id] or {}) do set[k] = v end
              changed[on.id] = set
            end
            set[(ty - on.oy) * SIDE + tx - on.ox] = 1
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

local now                          -- what is known of the frame being drawn
local reach = { -24, -24, 24, 24 } -- how far the last one saw round the player, in tiles

-- the tiles in view, as far as it is worth looking
local function bounds(scene, px, pz)
  local v, extent = scene.view, scene.field.extent or { x = 1, y = 1 }
  local x0, z0, x1, z1 = px - 10, pz - 10, px + 10, pz + 10
  if v then
    local wide, high = 256 * extent.x / v.scale, 192 * extent.y / v.scale
    for _, c in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do
      local sx, sy = c[1] * wide, c[2] * high
      local over = v.sin + sy * v.cos * v.inv
      local z = over > 0.02 and sy / over or c[2] * 64 * CELL
      if math.abs(z) > 64 * CELL then z = c[2] * 64 * CELL end
      local x = sx * math.max(0.1, 1 - z * v.cos * v.inv)
      x, z = (v.x + x * v.rx - z * v.rz) / CELL, (v.z + x * v.rz + z * v.rx) / CELL
      x0, z0 = math.min(x0, math.max(x, px - 72)), math.min(z0, math.max(z, pz - 72))
      x1, z1 = math.max(x1, math.min(x, px + 72)), math.max(z1, math.min(z, pz + 72))
    end
  end
  return x0 - 5, z0 - 8, x1 + 5, z1 + 10 -- high things show from farther south, low ground from farther north
end

-- lib/fog's description of the world: every square in reach
local function sceneOf(field, p, x, z)
  local zone, maps = field:zone(p.map), {}
  local hx, hz = floor((x + 0.5) / SIDE), floor((z + 0.5) / SIDE)
  local home = zone and square(field, p, hx, hz)
  if not home then return nil end
  maps[1] = home
  for cz = floor((z + reach[2]) / SIDE), floor((z + reach[4]) / SIDE) do
    for cx = floor((x + reach[1]) / SIDE), floor((x + reach[3]) / SIDE) do
      local at = (cx ~= hx or cz ~= hz) and square(field, p, cx, cz)
      if at then maps[#maps + 1] = at end
    end
  end
  return { mapId = "ZONE_" .. zone.id, maps = maps, px = x * CELL, py = z * CELL, room = zone.indoor or false }
end

local function send(sh, s, v, mask, dark)
  sh:send("hazyMask", mask.canvas)
  sh:send("hazySize", { mask.w, mask.h })
  sh:send("hazyOrigin", { mask.x, mask.y })
  sh:send("hazyPlayer", { s.px / CELL + 0.5, s.py / CELL + 0.5 })
  sh:send("hazyClear", s.clear + 0.5)
  sh:send("hazyColor", dark and { 0, 0, 0 } or V.fog.FOG) -- (an unlit cave is black)
  sh:send("hazyDrift", (love.timer.getTime() * 0.06) % 512)
  sh:send("hazyLift", V.scenes.lift())
end
-- (only the camera is not known before the game has worked it out)
local function look(sh, v)
  sh:send("hazyEye", { v.x / CELL, v.z / CELL })
  sh:send("hazyCam", { v.sin, v.cos, v.inv })
  sh:send("hazyAxis", { v.rx, v.rz })
end

function M.install()
  local Scene, Field = part("field.Scene"), part("Field")
  local Dark, Menu = part("field.Dark"), part("Menu")
  local Street = part("field.StreetCrowd")
  local G = love.graphics

  patch(Scene, "new", function(new, ...)
    local make = G.newShader
    local found
    G.newShader = function(code, ...)
      if type(code) == "string" and not found then
        local ours, missing = hazed(code)
        if ours then
          found = true
          local ok, made = pcall(make, ours, ...)
          if ok then return made end
          V.warn("this device can't draw the fog", made)
        elseif code:find("uniform bool actor", 1, true) then
          V.warn("the game draws its field another way now", missing)
        end
      end
      return make(code, ...)
    end
    local out = { pcall(new, ...) }
    G.newShader = make
    if not out[1] then error(out[2], 0) end
    return out[2]
  end)

  local function foggy(scene)
    local sh = scene.shader
    return sh and sh:hasUniform("hazy") and sh or nil
  end

  -- one Scene also draws films and other players' rooms
  local function ours(scene, p)
    local game = V.mod.game
    if not (game and p and game.player == p and scene.field == game.field and game.field.scene == scene) then return nil end
    if game.background ~= "field" or game.title or game.global or game.unionUi or game.unionRoom or game.cruise
      or game.musical or game.credits or elsewhere(p.map) then return nil end
    return game
  end

  -- the tile somebody stands on
  local function spot(field, p, o)
    local x, y = o.x, o.y
    if not (x and y) then return nil end
    if o.rail ~= nil then
      local Rails = part("field.Rails")
      local ok, sx, sy = pcall(Rails.spot, field, p, x, y, o.rail)
      if not (ok and sx) then return nil end
      return sx, sy
    end
    return x, y
  end

  -- who the story has brought in stays in sight, until the next map
  local shown, shownOn = {}, nil
  local function kept(list)
    local scene, p, fog = now.scene, now.player, V.fog
    local out = {}
    for _, o in ipairs(list) do
      local x, y = spot(scene.field, p, o)
      if now.talks and o.id and (o.step or o.icon or o.walking) then shown[o.id] = true end
      -- (what is a model of its own is drawn with the ground, and the fog covers it)
      if not x or o.id and shown[o.id] or V.scenes.lift() > 0.4 or scene:solid(o) or fog.clearedPixel(x * CELL, y * CELL) then
        out[#out + 1] = o
      end
    end
    return out
  end

  local season
  patch(Scene, "draw", function(draw, scene, p, time, ox, oy, ...)
    local game = ours(scene, p)
    local sh = foggy(scene)
    if not game then
      if scene.field == (V.mod.game or {}).field then V.fog.look(nil) end
      if sh then sh:send("hazy", false) end
      return draw(scene, p, time, ox, oy, ...)
    end
    now = nil
    V.try("scene", function()
      if season ~= (p.season or 0) then
        season = p.season or 0
        V.terrain.release()
      end
      if shownOn ~= p.map then shown, shownOn = {}, p.map end
      local x, z = whereabouts(scene.field, p, ox, oy)
      local s = sceneOf(scene.field, p, x, z)
      local black = s and Dark.uses(scene.field, p)
      if black then s.lit = Dark.lit(p) and 6 or 2 end
      -- a 3D view of another mod draws the world itself: only remember
      if V.fog.look(s, scene.pass ~= nil) and sh then
        now = { scene = scene, player = p, talks = game.script ~= nil, shader = sh, s = s, dark = black }
        local x0, z0, x1, z1 = bounds(scene, x, z)
        reach = { x0 - x - 4, z0 - z - 4, x1 - x + 4, z1 - z + 4 }
        if M.changed then
          M.changed = false
          V.fog.stale()
        end
        V.fog.prepare(x0 * CELL, z0 * CELL, (x1 - x0) * CELL, (z1 - z0) * CELL, true)
        local mask = V.fog.mask()
        if not mask.canvas then now = nil return end
        send(sh, s, scene.view, mask, black)
        sh:send("hazyRoom", s.room)
      end
    end)
    if sh then sh:send("hazy", now ~= nil) end
    local ok, err = pcall(draw, scene, p, time, ox, oy, ...)
    now = nil
    if sh then sh:send("hazy", false) end
    if not ok then error(err, 0) end
  end)

  -- The game has its camera by the time it asks how dark it is. Then the program
  -- gets it too, and what will stay empty gets its fog.
  local function begin(scene)
    now.looked = true
    local v, s = scene.view, now.s
    if not v then return end
    look(now.shader, v)
    local sh = not s.room and empty()
    if not sh then return end
    send(sh, s, v, V.fog.mask(), now.dark)
    look(sh, v)
    local extent = scene.field.extent or { x = 1, y = 1 }
    local wide, high = 256 * extent.x / v.scale + 2, 192 * extent.y / v.scale + 2
    G.push("all")
    G.setShader(sh)
    G.setDepthMode("always", false)
    G.setMeshCullMode("none")
    G.setColor(1, 1, 1, 1)
    G.rectangle("fill", -wide, -high, 2 * wide, 2 * high)
    G.pop()
  end
  patch(Dark, "radius", function(radius, field, ...)
    if now and not now.looked and now.scene.field == field then V.try("edge", begin, now.scene) end
    return radius(field, ...)
  end)

  patch(Scene, "block", function(block, scene, index, ...)
    local made = block(scene, index, ...)
    if now and now.scene == scene and not now.s.room and type(made) == "table" then
      V.try("buildings", function()
        for _, at in ipairs(now.s.maps) do
          if at.cell.index == index then note(scene.field, now.player, at, made) end
        end
      end)
    end
    return made
  end)

  -- everybody and everything that is about to be drawn, other mods' too
  patch(Field, "cast", function(cast, field, ...)
    local list = cast(field, ...)
    if not now or now.scene.field ~= field then return list end
    return V.try("hide", kept, list) or list
  end)
  patch(Field, "pose", function(pose, field, ...)
    local made = pose(field, ...)
    if not (now and made and type(made.list) == "table" and now.scene.field == field) then return made end
    local list = V.try("hide", kept, made.list)
    return list and setmetatable({ list = list }, { __index = made }) or made
  end)
  patch(Street, "draw", function(draw, field, p, time, actor)
    if not now then return draw(field, p, time, actor) end
    return draw(field, p, time, function(id, dir, frame, x, y, lift, absolute, hero, rail, ...)
      local sx, sy = spot(field, p, { x = x, y = y, rail = rail })
      if sx and V.scenes.lift() <= 0.4 and not V.fog.clearedPixel(sx * CELL, sy * CELL) then return end
      return actor(id, dir, frame, x, y, lift, absolute, hero, rail, ...)
    end)
  end)

  -- ------- the map on the second screen
  local opening
  patch(Menu, "idle", function(idle, menu, ...)
    idle(menu, ...)
    if not opening then V.try("minimap", M.onGear, menu) end
  end)
  patch(Menu, "draw", function(draw, menu, p, time, passive, ...)
    opening = true
    local ok, err = pcall(draw, menu, p, time, passive, ...)
    opening = false
    if not ok then error(err, 0) end
    if not passive then V.try("minimap", M.onMenu, menu, time) end
  end)

  V.mod.events:on("world.trainer_engaged", function(event)
    local who = type(event) == "table" and event.npc
    if type(who) == "table" and who.id then shown[who.id] = true end
  end)
  V.mod.events:on("save.writing", function() V.try("save", V.memory.flush) end)
  V.mod.events:on("session.ending", function()
    if not alive then return end
    alive, now = false, nil
    for i = #undo, 1, -1 do undo[i]() end
    if backdrop then backdrop:release() end
    V.terrain.release()
  end)
end

-- ------- is a scene on?

-- Skyarrow Bridge and the gate before it are filmed from outside, as in no other
-- place: there the view is the scene.
local FILMED = { [249] = true, [250] = true }

function M.watch()
  local game = V.mod.game
  local field, p = game and game.field, game and game.player
  local zone = p and field and field:zone(p.map)
  if not zone then return nil end
  local script = game.script ~= nil
  local out = { script = script, key = p.map, x = p.x, y = p.y,
    film = FILMED[zone.id] or field.wheelScene ~= nil and p.map == "zone:64" or field.departure ~= nil
      or field.castleEffect ~= nil or field.release ~= nil or field.cannonFlight ~= nil }
  if not script then return out end
  local ok, pose = pcall(field.pose, field, p)
  pose = ok and pose or nil
  local hero = pose and type(pose.player) == "table" and pose.player
  if hero and hero.x and hero.y then out.x, out.y = hero.x, hero.y end
  local pan = pose and pose.pan
  if pan and pan.x and pan.y then
    out.camera = math.abs(pan.x - p.x) + math.abs(pan.y - p.y) > 3
  end
  out.actors = {}
  for i, a in ipairs(pose and type(pose.list) == "table" and pose.list or field:actors(p)) do
    out.actors[i] = { a.id or i, a.x, a.y }
  end
  return out
end

-- ------- for the mini-map

-- the models of a square: the land, and what stands on it
function M.land(scene, at)
  if not at.cell.index or not scene.season then return nil end
  local field, p = scene.field, (V.mod.game or {}).player
  local area = field:zone(field:mapName(at.cell.owner)) or field:zone(p.map)
  return scene:block(at.cell.index, area, p)
end

function M.place()
  local game = V.mod.game
  local p, field = game and game.player, game and game.field
  local scene = field and field.scene
  if not (p and scene and scene.view and field:zone(p.map)) or game.global or game.unionUi or elsewhere(p.map) then return nil end
  local motion = game.motion
  local t = motion and motion.duration and motion.x and 1 - motion.elapsed / motion.duration or 0
  local x, z = whereabouts(field, p, t * (motion and motion.x or 0), t * (motion and motion.y or 0))
  local home = square(field, p, floor((x + 0.5) / SIDE), floor((z + 0.5) / SIDE))
  if not home then return nil end
  local place = { id = home.id, w = SIDE, h = SIDE, x = x, y = z, facing = p.rail == nil and p.dir or "down", parts = {},
    doors = {}, scene = scene, map = p.map }
  local far, owners = 17, {}
  for cz = floor((z - far) / SIDE), floor((z + far) / SIDE) do
    for cx = floor((x - far) / SIDE), floor((x + far) / SIDE) do
      local at = square(field, p, cx, cz)
      if at then
        place.parts[#place.parts + 1] = at
        owners[at.cell.owner] = true
      end
    end
  end
  for owner in pairs(owners) do
    local zone = field:zone(field:mapName(owner))
    for _, w in ipairs(zone and zone.warps or {}) do
      if not w.rail and w.x and w.y and math.abs(w.x - x) < far and math.abs(w.y - z) < far then
        place.doors[#place.doors + 1] = { x = w.x, y = w.y }
      end
    end
  end
  return place
end

local function walking(game)
  return game and game.player and game.background == "field" and not (game.global or game.unionUi or game.credits)
end

-- With both screens on, the lower one shows the C-Gear while you walk. Its lower
-- left corner has no buttons: the map is there.
function M.onGear(menu)
  local game = V.mod.game
  if not walking(game) or game.menu ~= menu then return end
  V.minimap.drawIn(47, 140, 34, 2)
end

-- The START menu takes that screen over, or the only one there is. There the map
-- stands at the foot of it, between EXIT and the button of the Ready menu.
function M.onMenu(menu, time)
  local game = V.mod.game
  if not walking(game) or game.menu ~= menu or menu.recomp then return end
  local G = love.graphics
  G.push()
  G.translate(0, menu:scroll(time))
  V.minimap.drawIn(111, 165, 25, 2)
  G.pop()
end

-- is the field up, for the map over it?
function M.state()
  local game = V.mod.game
  if not walking(game) or game.mode ~= "field" or game.script or game.menu and game.menu.closeAt then return nil end
  local Screens = V.engine("src.mods.DSScreens")
  if Screens and Screens.isOpen and Screens.isOpen(game) then return nil end
  -- the name of a place slides in at the top left
  if game.banner and game.time - game.banner < 3.5 and V.option("corner", "topright") == "topleft" then return nil end
  return "world"
end

return M
