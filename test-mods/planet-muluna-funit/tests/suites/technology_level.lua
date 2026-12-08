-- Muluna.set_technology_level clamps a granted level to the level range of the
-- technology prototype. The existing_save migration grants level 6 of
-- "thruster-fuel-productivity", and another mod can cap that technology at a
-- lower max_level. Factorio raises an error for a level above max_level.
local runner = require("__funit__.test_runner")
local helpers = require("__planet-muluna-funit__.tests.helpers")

local FORCE = "player"

local function with_restored_technology(name, body)
  local technology = game.forces[FORCE].technologies[name]
  local level = technology.level
  local researched = technology.researched
  local ok, err = pcall(body, technology)
  technology.researched = false
  technology.level = level
  technology.researched = researched
  if not ok then error(err, 0) end
end

runner.test("set_technology_level clamps a level above max_level", function()
  with_restored_technology("muluna-funit-capped-upgrade", function(technology)
    runner.assert(technology.prototype.max_level == 5, "fixture max_level should be 5, got " .. tostring(technology.prototype.max_level))
    -- Same order as the existing_save migration: research the technology, then set the level.
    technology.researched = true
    local ok, result = pcall(helpers.funit_call, "set_technology_level", FORCE, technology.name, 6)
    runner.assert(ok, "set_technology_level raised an error: " .. tostring(result))
    runner.assert(result == 5, "set_technology_level should return 5, got " .. tostring(result))
    runner.assert(technology.level == 5, "level should be 5, got " .. tostring(technology.level))
  end)
end)

runner.test("set_technology_level clamps a level below the first level", function()
  with_restored_technology("muluna-funit-capped-upgrade", function(technology)
    local result = helpers.funit_call("set_technology_level", FORCE, technology.name, 0)
    runner.assert(result == 1, "set_technology_level should return 1, got " .. tostring(result))
    runner.assert(technology.level == 1, "level should be 1, got " .. tostring(technology.level))
  end)
end)

runner.test("set_technology_level keeps level 6 of the infinite thruster-fuel-productivity", function()
  with_restored_technology("thruster-fuel-productivity", function(technology)
    runner.assert(technology.prototype.max_level > 6, "thruster-fuel-productivity should be infinite, max_level is " .. tostring(technology.prototype.max_level))
    technology.researched = true
    local result = helpers.funit_call("set_technology_level", FORCE, technology.name, 6)
    runner.assert(result == 6, "set_technology_level should return 6, got " .. tostring(result))
    runner.assert(technology.level == 6, "level should be 6, got " .. tostring(technology.level))
  end)
end)
