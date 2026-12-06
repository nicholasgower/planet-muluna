-- Data-stage setup for the oxygenated vehicle fixtures.
--
-- Muluna generates oxygenated-fuel variants for burner vehicles whose surface
-- conditions match Muluna. A vehicle can reference a surface property that
-- Muluna does not set on its planet (for example a property added by another
-- planet mod). PlanetsLib 2.5.4's data-stage `fits_surface_conditions` falls
-- back to `data.raw.surface_property`, which does not exist (the prototype type
-- is `surface-property`), so the data stage crashed in that case (#542).
--
-- Define a test property that Muluna does not set, with a non-zero default, and
-- two cars whose conditions fit and do not fit that default. Muluna's
-- data-final-fixes runs after this file; the check fixture then verifies that
-- only the fitting car got a Muluna variant.

local property_name = "planet-muluna-funit-oxygenated-surface"
local property_default = 5

data:extend({
  {
    type = "surface-property",
    name = property_name,
    hidden = true,
    default_value = property_default,
  },
})

local template = data.raw.car["car"]
assert(template, "car prototype is missing from the test fixtures")

local function add_test_car(name, condition)
  local car = table.deepcopy(template)
  car.name = name
  car.localised_name = { "entity-name.car" }
  car.surface_conditions = { condition }
  car.fast_replaceable_group = nil
  car.PlanetsLib_do_not_generate_variants = nil
  car.energy_source = table.deepcopy(template.energy_source)
  car.energy_source.type = "burner"
  car.energy_source.fuel_categories = { "chemical" }
  data:extend({ car })
end

add_test_car("planet-muluna-funit-oxygenated-car-fitting", {
  property = property_name,
  min = property_default,
  max = property_default,
})

add_test_car("planet-muluna-funit-oxygenated-car-not-fitting", {
  property = property_name,
  min = property_default + 1,
  max = property_default + 2,
})
