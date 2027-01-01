-- HAZY MEMORY / native: the mod handle the other files are given.
--
-- The DS games only run mods of API 3, and a manifest has one API
-- level for all its games. API 3 also puts a translation layer between a mod
-- and the hooks and events of Gen 1, 2 and 3, which this mod is not written
-- against: it uses those games' own shapes. So on Gen 1 to 3 this answers those
-- two with the engine's own, exactly what an API 2 mod gets, and passes all the
-- rest through. On Gen 4 and 5 it is the engine's handle, unchanged.

local mod = ...
if (tonumber(mod.generation) or 1) >= 4 then return mod end
local ok, Runtime = pcall(require, "src.mods.Runtime")
if not (ok and Runtime.hooks and Runtime.hooks.wrap and Runtime.events) then return mod end

local hooks, events = Runtime.hooks, Runtime.events
local own = {
  hooks = { wrap = function(_, name, fn, priority) return hooks:wrap(name, fn, priority, mod.id) end },
  events = {
    on = function(_, name, fn, priority) return events:on(name, fn, priority, mod.id) end,
    once = function(_, name, fn, priority) return events:once(name, fn, priority, mod.id) end,
    emit = function(_, name, payload) return mod.events:emit(name, payload) end,
  },
}

return setmetatable(own, {
  __index = function(_, key) return mod[key] end,
  __newindex = function(_, key, value) mod[key] = value end,
})
