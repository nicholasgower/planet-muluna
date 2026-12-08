-- Control-stage helper for technology levels.
--
-- Another mod can change the level range of a technology that Muluna defines.
-- For example, a mod can give the infinite "thruster-fuel-productivity" a
-- max_level of 5. Factorio raises an error when a script sets a level outside
-- the range of the prototype, so a migration that grants levels clamps the
-- level first.
local Public = {}

--- Sets the level of a technology, clamped to the level range of its prototype.
-- @param technology LuaTechnology
-- @param level uint The requested level.
-- @return uint The level that was set.
function Public.set_level(technology, level)
    local prototype = technology.prototype
    local clamped = math.max(prototype.level, math.min(level, prototype.max_level))
    technology.level = clamped
    return clamped
end

return Public
