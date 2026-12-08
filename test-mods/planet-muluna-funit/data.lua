-- Data-stage entry point for the Muluna FUnit fixtures.
--
-- The companion mod exists only for testing. It records data-stage checks in a
-- mod-data prototype so the runtime scenario can report them as FUnit tests.

data:extend({
  {
    type = "mod-data",
    name = "planet-muluna-funit-results",
    data = {
      -- [suite name][check id] = { ok = boolean, err = string|nil }
    },
  },
})

-- A multi-level technology with a max_level below 6. The technology_level suite
-- uses it to check that Muluna clamps a granted level to the level range of the
-- prototype, as another mod can cap "thruster-fuel-productivity" this way.
data:extend({
  {
    type = "technology",
    name = "muluna-funit-capped-upgrade",
    icon = "__base__/graphics/technology/automation-1.png",
    icon_size = 256,
    hidden = true,
    upgrade = true,
    max_level = 5,
    effects = {},
    unit = {
      count_formula = "10*L",
      time = 1,
      ingredients = { { "automation-science-pack", 1 } },
    },
  },
})

if settings.startup["planet-muluna-funit-enable-data-fixtures"].value then
  local manifest = require("prototypes.fixtures.manifest")
  for _, fixture in ipairs(manifest.data or {}) do
    require("prototypes.fixtures." .. fixture)
  end
end
