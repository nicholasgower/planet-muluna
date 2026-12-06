-- Data-final-fixes checks for Muluna's oxygenated vehicle variants.
--
-- The setup fixture adds two burner cars whose surface conditions reference a
-- property Muluna does not set on its planet. Their conditions fit and do not
-- fit the property's default value respectively. Muluna's data-final-fixes must
-- evaluate the default instead of crashing, generate a variant only for the
-- fitting car, and keep the existing gravity-conditioned vehicles working (#542).
local results = require("lib.results")

local SUITE = "oxygenated-vehicles"

local fitting = "planet-muluna-funit-oxygenated-car-fitting-PlanetsLib-muluna"
local not_fitting = "planet-muluna-funit-oxygenated-car-not-fitting-PlanetsLib-muluna"

results.check(SUITE, "missing-property-uses-default", function()
  local variant = data.raw.car[fitting]
  assert(variant, "no Muluna variant for a vehicle whose condition matches the missing property's default")
  assert(
    variant.energy_source.fuel_categories
      and variant.energy_source.fuel_categories[1] == "muluna-oxygenated-fuel",
    "the generated variant does not use the oxygenated fuel category"
  )
end)

results.check(SUITE, "missing-property-rejects-non-matching", function()
  assert(
    data.raw.car[not_fitting] == nil,
    "a Muluna variant was generated for a vehicle whose condition does not match the missing property's default"
  )
end)

results.check(SUITE, "gravity-conditioned-vehicles-still-handled", function()
  local variant = data.raw.car["car-PlanetsLib-muluna"]
  assert(variant, "the vanilla car no longer gets a Muluna variant")
  assert(
    variant.energy_source.fuel_categories
      and variant.energy_source.fuel_categories[1] == "muluna-oxygenated-fuel",
    "the vanilla car variant does not use the oxygenated fuel category"
  )
end)
