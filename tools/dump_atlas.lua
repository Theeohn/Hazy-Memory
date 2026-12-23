-- A driver for the engine (POKEPORT_DRIVER): writes every map of the running game
-- (tiles, heights, doors, edges, ledges) to DUMP_DIR, for tools/atlas.py.
local U = require("tests.drivers.util")
return function(game)
  U.wait(60) local GV=require("src.core.GameVersion") local ver,gen=GV.get(),GV.generation() local out=io.open((os.getenv("DUMP_DIR") or ".").."/"..ver..".txt","w")
  local ok,err=xpcall(function()
  local maps
  if gen==3 then for _=1,900 do if game.phase=="boot" and game.boot then break end U.wait(1) end game:_handleBootAction({action="new_game",name="RED",gender=0}) U.wait(60) maps=game.data.maps
  elseif gen==2 then for _=1,300 do if game.world and game.world.map then break end U.wait(1) end maps=game.world.maps else maps=game.data.maps end
  local C=gen==3 and require("src.core.game3.connections") local M3=gen==3 and require("src.core.game3.map")
  local shown=0 local Co=gen==3 and require("src.core.game3.collision")
  for id,def in pairs(maps) do
    local w,h,cell
    local J={} local P2=require("src.world.gen2.Permissions") local STEP={up={0,-1},down={0,1},left={-1,0},right={1,0}}
    if gen==3 then pcall(M3.ensureMidLayout,game,id,def) local L=def.midLayout if L then w,h=C.sizeOf(def) cell=function(x,y)
      if Co.isWaterOn(def,x,y) then return "~" end local c=L:collAt(x,y)
      if P2.isLedge(c) then for f in pairs(P2.ledgeFacings(c)) do local d=STEP[f] J[#J+1]={x-d[1],y-d[2],x+d[1],y+d[2]} end return "#" end
      return P2.isWalkable(c) and "." or "#" end end
    else local M=require(gen==1 and "src.world.Map" or "src.world.gen2.Map") local ts=gen==1 and game.data.tilesets[def.tileset] or game.world.tilesets[def.tileset] local m=M.new(def,ts) w,h=def.width*2,def.height*2
      cell=function(x,y) if m:isWaterCell(x,y) then return "~" end local f=m.isWalkableCell or m.isWalkable local ok=f(m,x,y)
        if gen==2 then local c=m:cellCollision(x,y) if P2.isLedge(c) then for f in pairs(P2.ledgeFacings(c)) do local d=STEP[f] J[#J+1]={x,y,x+2*d[1],y+2*d[2]} end end
          if not ok and (P2.isCutTree(c) or P2.isWhirlpool(c)) then return "T" end return ok and "." or "#" end
        for _,l in ipairs(game.data.field.ledges) do if (l.tileset or "OVERWORLD")==def.tileset and l.facing==l.input and l.standingTile==m:cellTile(x,y) then local d=STEP[l.facing] if x+d[1]>=0 and y+d[2]>=0 and x+d[1]<w and y+d[2]<h and m:cellTile(x+d[1],y+d[2])==l.ledgeTile then J[#J+1]={x,y,x+2*d[1],y+2*d[2]} end end end
        if not ok and def.tileset=="OVERWORLD" and m:cellTile(x,y)==0x3d then local bl=m:blockAt(math.floor(x/2),math.floor(y/2)) for _,sw in ipairs(game.data.field.cutTreeSwaps) do if sw.before==bl then return "T" end end end
        return ok and "." or "#" end end
    if w then
      out:write("MAP ",id," ",w," ",h," ",tostring(def.mapType or def.environment or def.tileset),"\n")
      for _,wp in ipairs(def.warps or {}) do if shown<2 then shown=shown+1  end
        out:write("W ",tostring(wp.x)," ",tostring(wp.y)," ",tostring(wp.destMap or wp.dest or wp.map or wp.mapId or wp.toMap)," ",tostring(wp.destWarp or wp.destWarpId or wp.warp or wp.warpId or wp.index or 0),"\n") end
      if gen==3 then for _,c in ipairs(C.each(def)) do out:write("C ",c.dir," ",c.map," ",tostring(c.offset),"\n") end
        for _,k in ipairs(def.connections or {}) do if type(k)=="table" and (k.dir=="dive" or k.dir=="emerge" or k.direction=="dive") then out:write("D ",tostring(k.map or k.mapId),"\n") end end
      else for dir,c in pairs(def.connections or {}) do out:write("C ",dir," ",tostring(c.mapId or c.map)," ",tostring(c.offset or 0),"\n") end end
      for _,o in ipairs(def.objects or {}) do local s=o.sight or o.range or o.trainerRange or o.sightRange if o.trainerClass or o.trainer or s then out:write("T ",tostring(o.x)," ",tostring(o.y)," ",tostring(s),"\n") end end
      for y=0,h-1 do local r={} for x=0,w-1 do r[#r+1]=cell(x,y) end out:write("R ",table.concat(r),"\n") if gen==3 then local e={} for x=0,w-1 do e[#e+1]=("%x"):format(def.midLayout:elevAt(x,y) or 0) end out:write("E ",table.concat(e),"\n") end end
      if gen==3 then local Dv=require("src.core.game3.dive") for y=0,h-1 do for x=0,w-1 do local b=Co.behaviorOn(def,x,y)
        if Dv.isUnderwaterMap(def) then if not Dv.isUnableToEmerge(b) then out:write("V ",x," ",y,"\n") end elseif Dv.isDiveable(b) then out:write("V ",x," ",y,"\n") end end end end
      for _,j in ipairs(J) do out:write(("J %d %d %d %d\n"):format(j[1],j[2],j[3],j[4])) end
    end end end,debug.traceback)
  print("DUMP",ver,ok,err) out:close() love.event.quit() end
