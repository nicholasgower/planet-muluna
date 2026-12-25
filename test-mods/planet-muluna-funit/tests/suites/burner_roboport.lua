-- Runtime tests for burner/vacuum roboports.
--
-- A burner roboport is a refueler assembling machine with a hidden roboport at
-- the same position. The refueler burns `muluna-roboport-propellant` and the
-- crafting event transfers energy into the hidden roboport. These tests cover
-- registration, the locked refuel recipe, energy transfer, full/empty statuses,
-- destruction cleanup, and the missing-storage guard.
local runner = require("__funit__.test_runner")
local helpers = require("__planet-muluna-funit__.tests.helpers")

local PROPELLANT = "muluna-roboport-propellant"
local REFUEL_RECIPE = "burner-roboport-refuel-muluna"
local STATUS_REFUELING = "custom-status.muluna-burner-roboport-refueling"
local STATUS_FULL = "custom-status.muluna-burner-roboport-full"
local STATUS_EMPTY = "custom-status.muluna-burner-roboport-empty"

local function get_constants()
  return prototypes.mod_data["muluna-constants"].data
end

local function get_roboport_config()
  local roboports = get_constants().vacuum_roboports
  runner.assert(type(roboports) == "table", "vacuum_roboports constants are missing")
  for _, machine in pairs(roboports) do
    runner.assert(machine.refueler, "vacuum roboport entry has no refueler")
    runner.assert(machine.roboport, "vacuum roboport entry has no roboport")
    return machine
  end
  error("vacuum_roboports constants are empty")
end

runner.test("burner roboport: refueler pressure is capped at 50000", function()
  local machine = get_roboport_config()
  local prototype = prototypes.entity[machine.refueler]
  runner.assert(prototype ~= nil, "burner roboport refueler prototype is missing")

  local pressure_condition
  for _, condition in pairs(prototype.surface_conditions or {}) do
    if condition.property == "pressure" then
      pressure_condition = condition
      break
    end
  end

  runner.assert(pressure_condition ~= nil, "burner roboport refueler has no pressure condition")
  runner.assert(pressure_condition.min == 3, "burner roboport refueler pressure minimum should be 3")
  runner.assert(pressure_condition.max == 50000, "burner roboport refueler pressure maximum should be 50000")
end)

local function status_name(entity)
  local status = entity.custom_status
  return status and status.label and status.label[1] or nil
end

local function clean_areas()
  pcall(helpers.reset_test_areas)
end

local function with_clean_areas(fn)
  clean_areas()
  local ok, err = xpcall(fn, debug.traceback)
  clean_areas()
  if not ok then
    error(err, 0)
  end
end

local function build_roboport(surface, machine, position)
  local refueler = helpers.entity_at(surface, machine.refueler, position)
  runner.assert(
    refueler and refueler.valid,
    "could not create " .. machine.refueler .. " at ("
      .. tostring(position.x) .. ", " .. tostring(position.y) .. ")"
  )
  local data = helpers.funit_call("get_burner_roboport_data", refueler.unit_number)
  runner.assert(data ~= nil, "burner roboport was not registered in storage")
  runner.assert(data.refueler == refueler, "storage entry points at the wrong refueler")
  runner.assert(data.roboport and data.roboport.valid, "burner roboport has no valid hidden roboport")
  runner.assert(data.roboport.name == machine.roboport, "hidden roboport has the wrong prototype name")
  runner.assert(
    math.abs(data.roboport.position.x - refueler.position.x) < 0.1
      and math.abs(data.roboport.position.y - refueler.position.y) < 0.1,
    "hidden roboport is not at the refueler position"
  )
  return refueler, data
end

runner.test("burner roboport: build links a roboport and locks the refuel recipe", function()
  with_clean_areas(function()
    local surface = helpers.get_muluna()
    local machine = get_roboport_config()
    local center = helpers.center(helpers.muluna_area())
    local refueler, data = build_roboport(surface, machine, center)

    runner.assert(data.roboport.force == refueler.force, "roboport force does not match the refueler")
    local recipe = refueler.get_recipe()
    runner.assert(recipe ~= nil, "refueler has no recipe")
    runner.assert(
      recipe.name == REFUEL_RECIPE,
      "refueler recipe should be " .. REFUEL_RECIPE .. ", got " .. tostring(recipe.name)
    )
    runner.assert(refueler.recipe_locked == true, "refueler recipe is not locked")
    runner.assert(refueler.get_fluid_count(PROPELLANT) == 0, "new refueler starts with propellant")
    runner.assert(refueler.disabled_by_script == false, "new refueler starts disabled")
    runner.assert(status_name(refueler) == STATUS_EMPTY, "new refueler is not marked empty")
    runner.assert(status_name(data.roboport) == STATUS_EMPTY, "new roboport is not marked empty")
  end)
end)

runner.test("burner roboport: placement preserves the refueler's rotation and flip", function()
  with_clean_areas(function()
    local surface = helpers.get_muluna()
    local machine = get_roboport_config()
    local center = helpers.center(helpers.muluna_area())

    -- Model a player placing a flipped refueler: the engine applies the flip
    -- before the build event, and the handler's fixed recipe must not clear it.
    local refueler = helpers.entity_at(surface, machine.refueler, center, {
      direction = defines.direction.west,
      raise_built = false,
    })
    runner.assert(refueler and refueler.valid, "could not create a rotated refueler")
    runner.assert(refueler.flip({ horizontal = true }), "could not flip the refueler")
    local expected_direction = refueler.direction
    runner.assert(
      refueler.mirroring == true,
      "refueler did not report its flip before building, mirroring=" .. tostring(refueler.mirroring)
    )

    script.raise_event(defines.events.script_raised_built, { entity = refueler, tick = game.tick })

    local data = helpers.funit_call("get_burner_roboport_data", refueler.unit_number)
    runner.assert(data ~= nil, "rotated and flipped burner roboport was not registered in storage")
    runner.assert(
      refueler.direction == expected_direction,
      "refueler direction changed from " .. tostring(expected_direction) .. " to " .. tostring(refueler.direction)
    )
    runner.assert(
      refueler.mirroring == true,
      "refueler lost its flip during placement, mirroring=" .. tostring(refueler.mirroring)
    )
  end)
end)

runner.test("burner roboport: propellant crafting transfers energy into the roboport", function()
  with_clean_areas(function()
    local surface = helpers.get_muluna()
    local machine = get_roboport_config()
    local center = helpers.center(helpers.muluna_area())
    local refueler, data = build_roboport(surface, machine, center)

    local inserted = refueler.insert_fluid({ name = PROPELLANT, amount = 500 })
    runner.assert(inserted > 0, "could not insert propellant into the refueler")
    runner.assert(refueler.get_fluid_count(PROPELLANT) > 0, "refueler has no propellant after insert")

    data.roboport.energy = 0
    local ok, err = pcall(helpers.funit_call, "short_update_roboport", refueler.unit_number)
    runner.assert(ok, "short_update_roboport errored: " .. tostring(err))
    runner.assert(data.roboport.energy > 0, "short_update_roboport did not add energy")
    runner.assert(refueler.disabled_by_script == false, "refueler disabled before reaching full energy")
    runner.assert(status_name(refueler) == STATUS_REFUELING, "refueler status is not refueling")
    runner.assert(status_name(data.roboport) == STATUS_REFUELING, "roboport status is not refueling")
  end)
end)

runner.test("burner roboport: reaching the high-energy cutoff disables the refueler", function()
  with_clean_areas(function()
    local surface = helpers.get_muluna()
    local machine = get_roboport_config()
    local center = helpers.center(helpers.muluna_area())
    local refueler, data = build_roboport(surface, machine, center)

    refueler.insert_fluid({ name = PROPELLANT, amount = 500 })
    data.roboport.energy = 1e15

    local ok, err = pcall(helpers.funit_call, "short_update_roboport", refueler.unit_number)
    runner.assert(ok, "short_update_roboport errored at full energy: " .. tostring(err))
    runner.assert(refueler.disabled_by_script == true, "refueler is not disabled at full energy")
    runner.assert(status_name(refueler) == STATUS_FULL, "refueler status is not full")
    runner.assert(status_name(data.roboport) == STATUS_FULL, "roboport status is not full")
  end)
end)

runner.test("burner roboport: short update is safe without a registered refueler", function()
  with_clean_areas(function()
    local surface = helpers.get_muluna()
    local machine = get_roboport_config()
    local center = helpers.center(helpers.muluna_area())
    local refueler = helpers.entity_at(
      surface,
      machine.refueler,
      { x = center.x - 25, y = center.y },
      { raise_built = false }
    )
    runner.assert(refueler and refueler.valid, "could not create an unregistered refueler")
    runner.assert(
      helpers.funit_call("get_burner_roboport_data", refueler.unit_number) == nil,
      "unbuilt refueler was registered in storage"
    )

    local ok, err = pcall(helpers.funit_call, "short_update_roboport", refueler.unit_number)
    runner.assert(ok, "short_update_roboport errored without storage: " .. tostring(err))
  end)
end)

runner.test("burner roboport: destroying the refueler removes the roboport", function()
  with_clean_areas(function()
    local surface = helpers.get_muluna()
    local machine = get_roboport_config()
    local center = helpers.center(helpers.muluna_area())
    local refueler, data = build_roboport(surface, machine, center)
    local unit_number = refueler.unit_number

    local ok, err = pcall(function()
      refueler.destroy({ raise_destroy = true })
    end)
    runner.assert(ok, "destroying the refueler errored: " .. tostring(err))
    runner.assert(not refueler.valid, "refueler is still valid after destroy")
    runner.assert(not data.roboport.valid, "hidden roboport survived the refueler")
    runner.assert(
      helpers.funit_call("get_burner_roboport_data", unit_number) == nil,
      "storage entry survived the refueler"
    )
    runner.assert(
      helpers.storage().active_burner_roboports[unit_number] == nil,
      "refueler survived in active_burner_roboports"
    )
  end)
end)

runner.test("burner roboport: destroying the roboport removes the refueler", function()
  with_clean_areas(function()
    local surface = helpers.get_muluna()
    local machine = get_roboport_config()
    local center = helpers.center(helpers.muluna_area())
    local refueler, data = build_roboport(surface, machine, center)
    local unit_number = refueler.unit_number

    local ok, err = pcall(function()
      data.roboport.destroy({ raise_destroy = true })
    end)
    runner.assert(ok, "destroying the hidden roboport errored: " .. tostring(err))
    runner.assert(not data.roboport.valid, "roboport is still valid after destroy")
    runner.assert(not refueler.valid, "refueler survived its hidden roboport")
    runner.assert(
      helpers.funit_call("get_burner_roboport_data", unit_number) == nil,
      "storage entry survived the hidden roboport"
    )
  end)
end)

runner.test("burner roboport: an inserter can remove robots from the hidden roboport", function()
  -- Regression coverage for issue #522: the refueler and the hidden roboport
  -- share a position, so inserters must skip the refueler when extracting
  -- robots. The refueler already opts out of automated insertion; without the
  -- matching removal flag an inserter picks the (empty) refueler and waits.
  clean_areas()
  local surface = helpers.get_muluna()
  local machine = get_roboport_config()
  local center = helpers.center(helpers.muluna_area())
  local refueler, data = build_roboport(surface, machine, center)

  local robot_name = "logistic-robot"
  local robot_inventory = data.roboport.get_inventory(defines.inventory.roboport_robot)
  runner.assert(robot_inventory ~= nil, "hidden roboport has no robot inventory")
  local inserted = robot_inventory.insert({ name = robot_name, count = 10 })
  runner.assert(inserted == 10, "could not insert robots into the hidden roboport, inserted " .. tostring(inserted))

  local chest = helpers.entity_at(surface, "steel-chest", { x = center.x + 3.5, y = center.y })
  local inserter = helpers.entity_at(
    surface,
    "burner-inserter",
    { x = center.x + 2.5, y = center.y },
    { direction = defines.direction.west }
  )
  runner.assert(chest and chest.valid, "could not create the output chest")
  runner.assert(inserter and inserter.valid, "could not create the output inserter")
  inserter.insert({ name = "coal", count = 10 })

  local chest_inventory = chest.get_inventory(defines.inventory.chest)
  local finished = false
  local function finish()
    if finished then return end
    finished = true
    clean_areas()
  end

  helpers.wait_until(runner, function()
    return chest_inventory.get_item_count(robot_name) > 0
  end, {
    timeout = 180,
    interval = 10,
    message = "inserter did not remove a robot from the burner roboport",
    on_success = finish,
    on_failure = finish,
  })
end)

runner.test("burner roboport: multiple roboports are tracked independently", function()
  with_clean_areas(function()
    local surface = helpers.get_muluna()
    local machine = get_roboport_config()
    local center = helpers.center(helpers.muluna_area())
    local first, first_data = build_roboport(surface, machine, { x = center.x - 25, y = center.y })
    local second, second_data = build_roboport(surface, machine, { x = center.x + 25, y = center.y })

    first.destroy({ raise_destroy = true })
    runner.assert(not first_data.roboport.valid, "first roboport survived its refueler")
    runner.assert(second.valid, "destroying the first refueler invalidated the second")
    runner.assert(second_data.roboport.valid, "destroying the first refueler invalidated the second roboport")
    runner.assert(
      helpers.funit_call("get_burner_roboport_data", second.unit_number) ~= nil,
      "destroying the first refueler removed the second storage entry"
    )
  end)
end)

runner.test("burner roboport: raise_on_crafted refuels without a remote call", function()
  clean_areas()
  local surface = helpers.get_muluna()
  local machine = get_roboport_config()
  local center = helpers.center(helpers.muluna_area())
  local refueler, data = build_roboport(surface, machine, center)
  local constants = get_constants()
  local expected_energy = constants.burner_roboport_fluid_per_craft * 0.1 * 1000000

  local recipe_prototype = prototypes.recipe[REFUEL_RECIPE]
  runner.assert(
    recipe_prototype and recipe_prototype.on_crafted_event ~= nil,
    REFUEL_RECIPE .. " has no on_crafted_event"
  )

  local inserted = refueler.insert_fluid({ name = PROPELLANT, amount = 1000 })
  runner.assert(inserted == 1000, "could not insert roboport propellant, inserted " .. tostring(inserted))
  data.roboport.energy = 0
  refueler.crafting_progress = 0.999

  runner.after_n_ticks_do(3, function()
    runner.assert(
      data.roboport.energy >= expected_energy,
      "raise_on_crafted did not refuel the roboport, energy=" .. tostring(data.roboport.energy)
        .. " expected at least " .. tostring(expected_energy)
    )
    runner.assert(
      refueler.get_fluid_count(PROPELLANT) < 1000,
      "refueler did not consume propellant while crafting"
    )
    runner.assert(
      status_name(refueler) == STATUS_REFUELING,
      "refueler status after raise_on_crafted is " .. tostring(status_name(refueler))
    )
    clean_areas()
  end)
end)

runner.test("burner roboport: child index resolves each pair independently", function()
  -- Regression guard for the reverse index: destroying a hidden roboport must
  -- remove only its own pair and leave the other pairs' index entries intact.
  with_clean_areas(function()
    local surface = helpers.get_muluna()
    local machine = get_roboport_config()
    local center = helpers.center(helpers.muluna_area())
    local first, first_data = build_roboport(surface, machine, { x = center.x - 25, y = center.y })
    local second, second_data = build_roboport(surface, machine, { x = center.x + 25, y = center.y })

    local first_roboport_unit = first_data.roboport.unit_number
    local second_roboport_unit = second_data.roboport.unit_number
    local children = helpers.storage().burner_roboport_children
    runner.assert(type(children) == "table", "storage.burner_roboport_children is missing")
    runner.assert(
      children[first_roboport_unit] == first.unit_number,
      "child index does not map the first roboport to its refueler"
    )
    runner.assert(
      children[second_roboport_unit] == second.unit_number,
      "child index does not map the second roboport to its refueler"
    )

    first_data.roboport.destroy({ raise_destroy = true })
    runner.assert(not first.valid, "destroying the first roboport did not remove its refueler")
    runner.assert(second.valid, "destroying the first roboport removed the second refueler")

    local after = helpers.storage()
    runner.assert(
      after.burner_roboport_children[first_roboport_unit] == nil,
      "the destroyed pair left a stale child index entry"
    )
    runner.assert(
      after.burner_roboport_children[second_roboport_unit] == second.unit_number,
      "destroying the first pair removed the second pair's child index entry"
    )

    second_data.roboport.destroy({ raise_destroy = true })
    runner.assert(not second.valid, "the second roboport no longer resolves to its refueler")
  end)
end)

runner.test("burner roboport: child lookup falls back when the index is missing", function()
  with_clean_areas(function()
    local surface = helpers.get_muluna()
    local machine = get_roboport_config()
    local center = helpers.center(helpers.muluna_area())
    local refueler, data = build_roboport(surface, machine, center)
    local refueler_unit = refueler.unit_number
    local roboport_unit = data.roboport.unit_number

    helpers.funit_call("set_compound_child_index", "burner_roboport_children", roboport_unit, nil)
    runner.assert(
      helpers.storage().burner_roboport_children[roboport_unit] == nil,
      "could not remove the child index entry"
    )

    data.roboport.destroy({ raise_destroy = true })
    runner.assert(not refueler.valid, "the roboport did not remove its refueler through the fallback scan")
    runner.assert(
      helpers.funit_call("get_burner_roboport_data", refueler_unit) == nil,
      "the storage entry survived the fallback cleanup"
    )
  end)
end)

runner.test("burner roboport: a stale child index entry does not remove another pair", function()
  with_clean_areas(function()
    local surface = helpers.get_muluna()
    local machine = get_roboport_config()
    local center = helpers.center(helpers.muluna_area())
    local first, first_data = build_roboport(surface, machine, { x = center.x - 25, y = center.y })
    local second, second_data = build_roboport(surface, machine, { x = center.x + 25, y = center.y })
    local first_roboport_unit = first_data.roboport.unit_number
    local second_roboport_unit = second_data.roboport.unit_number
    local second_unit = second.unit_number

    helpers.funit_call(
      "set_compound_child_index",
      "burner_roboport_children",
      first_roboport_unit,
      second_unit
    )

    first_data.roboport.destroy({ raise_destroy = true })
    runner.assert(not first.valid, "the first refueler survived its roboport")
    runner.assert(second.valid, "a stale index entry removed the wrong refueler")
    runner.assert(second_data.roboport.valid, "a stale index entry destroyed the wrong roboport")

    local after = helpers.storage()
    runner.assert(
      after.burner_roboport_children[second_roboport_unit] == second_unit,
      "the wrong pair's index entry was removed"
    )
    runner.assert(
      after.burner_roboport_children[first_roboport_unit] == nil,
      "the destroyed pair left its index entry behind"
    )
  end)
end)

runner.test("burner roboport: roboport destroyed after a silent refueler removal does not crash", function()
  with_clean_areas(function()
    local surface = helpers.get_muluna()
    local machine = get_roboport_config()
    local center = helpers.center(helpers.muluna_area())
    local refueler, data = build_roboport(surface, machine, center)
    local unit_number = refueler.unit_number
    local roboport_unit = data.roboport.unit_number

    refueler.destroy({ raise_destroy = false })
    runner.assert(not refueler.valid, "the refueler is still valid after a silent destroy")
    runner.assert(data.roboport.valid, "the roboport died with the silently removed refueler")

    local ok, err = pcall(function()
      data.roboport.destroy({ raise_destroy = true })
    end)
    runner.assert(ok, "destroying the orphaned roboport crashed: " .. tostring(err))
    runner.assert(
      helpers.funit_call("get_burner_roboport_data", unit_number) == nil,
      "the orphaned pair is still in storage"
    )
    runner.assert(
      helpers.storage().burner_roboport_children[roboport_unit] == nil,
      "the orphaned pair left its child index entry behind"
    )
  end)
end)
