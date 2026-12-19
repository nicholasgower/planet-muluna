-- Fixture manifest for the Muluna FUnit suite.
--
-- Each list holds fixture module names inside prototypes/fixtures/. They are
-- required by the matching stage entry point (data.lua / data-updates.lua /
-- data-final-fixes.lua).
return {
  data = {
    "data_cells_setup",
    "oxygenated_vehicles_setup",
  },
  data_updates = {
    "science_discovery_setup",
  },
  data_final_fixes = {
    "data_cells",
    "lunar_rocks",
    "planet",
    "science",
    "science_discovery",
    "science_legacy_snapshot",
    "telescope",
    "heat_roboport",
    "nav_beacon",
    "ground_diggers",
    "greenhouse_seedless",
    "recycling",
    "oxygenated_vehicles",
    "cargo_drops",
    "api_helpers",
    "muluna_tiles",
    "prototype_integrity",
    "sprite_assets",
    "content_references",
    "any_planet_start",
    "aai",
    "brevven",
    "crushing_industry",
    "planets",
  },
}
