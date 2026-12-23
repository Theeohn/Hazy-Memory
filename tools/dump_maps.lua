-- A driver for the engine (POKEPORT_DRIVER): writes the tile numbers of every
-- map of the running game to DUMP_DIR, for tools/learn_landmarks.py.
local U = require("tests.drivers.util")
return function(game)
  U.wait(60)
  local GV = require("src.core.GameVersion")
  local ver, gen = GV.get(), GV.generation()
  local out = io.open((os.getenv("DUMP_DIR") or ".").."/"..ver..".txt","w")
  local ok, err = xpcall(function()
  if gen == 3 then
    for _=1,900 do if game.phase=="boot" and game.boot then break end U.wait(1) end
    game:_handleBootAction({ action = "new_game", name = "RED", gender=0 })
    U.wait(60)
    local Map=require("src.core.game3.map"); local C=require("src.core.game3.connections")
    local n=0
    for id,def in pairs(game.data.maps) do
      local ok=pcall(Map.ensureMidLayout,game,id,def)
      local L=def.midLayout
      if n<1 then n=1; for k,v in pairs(def) do print("DEF",k,v) end; if L then for k,v in pairs(L) do print("LAY",k,v) end end end
      if L then
        local w,h=C.sizeOf(def)
        out:write("MAP ",id," ",w," ",h," ",tostring(def.pair or L.pair)," ",tostring(def.mapType or def.type or def.environment),"\n")
        for _,wp in ipairs(def.warps or {}) do out:write("W ",wp.x," ",wp.y,"\n") end
        for y=0,h-1 do local r={} for x=0,w-1 do
          local mid=L:midAt(x,y) or -1
          local col=L:collAt(x,y) or 0
          r[#r+1]=mid..(col~=0 and "#" or "") end out:write("R ",table.concat(r," "),"\n") end
      end
    end
  else
    local maps, load
    if gen==1 then
      maps=game.data.maps; local ML=require("src.world.MapLoader"); load=function(id) return ML.load(game.data,id) end
    else
      for _=1,300 do if game.world then break end U.wait(1) end; game=setmetatable({data={maps=game.world.maps,tilesets=game.world.tilesets}},{__index=game}); maps=game.data.maps; local M=require("src.world.gen2.Map"); 
      print("G2MAP"); for k,v in pairs(M) do io.write(k," ") end print()
      load=function(id) return M.new(maps[id], (game.data.tilesets or game.data.gen2Tilesets)[maps[id].tileset]) end
    end
    local n=0
    for id,def in pairs(maps) do
      if n<1 then n=1; for k,v in pairs(def) do print("DEF",k,v) end end
      local ok,m=pcall(load,id)
      if not ok then print("ERR",id,m) else
        local w,h=def.width*2,def.height*2
        out:write("MAP ",id," ",w," ",h," ",tostring(def.tileset)," ",tostring(def.environment or def.mapType or def.permission or (def.connections and next(def.connections) and "conn")),"\n")
        for _,wp in ipairs(def.warps or {}) do out:write("W ",wp.x," ",wp.y,"\n") end
        for y=0,h-1 do local r={} for x=0,w-1 do
          local t={} for j=0,1 do for i=0,1 do t[#t+1]=tostring(m:tileAt(x*2+i,y*2+j)) end end
          local walk; if gen==1 then walk=m:isWalkableCell(x,y) else walk=m:isWalkable(x,y) end
          r[#r+1]=table.concat(t,",")..(walk and "" or "#") end out:write("R ",table.concat(r," "),"\n") end
      end
    end
  end end, debug.traceback)
  print("DUMP",ver,ok,err) out:close()
  love.event.quit()
end
