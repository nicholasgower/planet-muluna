-- Data-stage checks for the Crushing Industry compatibility patch.
--
-- With Crushing Industry installed, Muluna renames the Crusher and Crusher 2
-- to "Space Crusher" and restricts them to space platforms and Muluna. This
-- fixture is registered only when Crushing Industry is active; the other FUnit
-- mod sets require this file without recording any results.
local results = require("lib.results")

local SUITE = "crushing_industry"

if not mods["crushing-industry"] then
  return
end

local CRUSHERS = { "crusher", "crusher-2" }

---Read a surface property value, falling back to the prototype default.
local function surface_property_value(properties, property)
  local value = properties[property]
  if value ~= nil then
    return value
  end
  local definition = data.raw["surface-property"] and data.raw["surface-property"][property]
  return definition and definition.default_value or nil
end

---Whether a prototype's surface conditions allow a surface with these properties.
local function surface_allowed(prototype, properties)
  for _, condition in ipairs(prototype.surface_conditions or {}) do
    local value = surface_property_value(properties, condition.property)
    if condition.min ~= nil and (value == nil or value < condition.min) then
      return false
    end
    if condition.max ~= nil and (value == nil or value > condition.max) then
      return false
    end
  end
  return true
end

local function describe_conditions(prototype)
  local parts = {}
  for _, condition in ipairs(prototype.surface_conditions or {}) do
    parts[#parts + 1] = string.format(
      "%s%s%s",
      condition.property,
      condition.min ~= nil and (" min=" .. tostring(condition.min)) or "",
      condition.max ~= nil and (" max=" .. tostring(condition.max)) or ""
    )
  end
  return #parts > 0 and table.concat(parts, ", ") or "none"
end

results.check(SUITE, "crushing-industry-loaded", function()
  assert(mods["crushing-industry"], "crushing-industry is not active")
end)

results.check(SUITE, "space-crushers-allow-muluna", function()
  local muluna = data.raw["planet"]["muluna"]
  assert(muluna, "planet muluna is missing")
  assert(
    muluna.surface_properties and muluna.surface_properties.gravity == 2,
    "Muluna gravity is " .. tostring(muluna.surface_properties and muluna.surface_properties.gravity)
      .. ", expected 2"
  )

  for _, name in ipairs(CRUSHERS) do
    local prototype = data.raw["assembling-machine"] and data.raw["assembling-machine"][name]
    assert(prototype, "assembling-machine/" .. name .. " is missing")
    assert(
      prototype.surface_conditions and #prototype.surface_conditions > 0,
      name .. " should be restricted to space platforms and Muluna"
    )
    assert(
      surface_allowed(prototype, muluna.surface_properties),
      name .. " surface conditions ("
        .. describe_conditions(prototype)
        .. ") reject Muluna (gravity "
        .. tostring(muluna.surface_properties.gravity)
        .. ")"
    )
  end
end)

results.check(SUITE, "space-crushers-allow-space-platforms", function()
  local space_platform_properties = {
    gravity = 0,
    pressure = 0,
    oxygen = 0,
    ["is-muluna"] = 0,
    ["magnetic-field"] = 0,
  }
  for _, name in ipairs(CRUSHERS) do
    local prototype = data.raw["assembling-machine"] and data.raw["assembling-machine"][name]
    assert(prototype, "assembling-machine/" .. name .. " is missing")
    assert(
      surface_allowed(prototype, space_platform_properties),
      name .. " surface conditions ("
        .. describe_conditions(prototype)
        .. ") reject space platforms"
    )
  end
end)

results.check(SUITE, "space-crushers-exclude-nauvis", function()
  local nauvis = data.raw["planet"]["nauvis"]
  assert(nauvis, "planet nauvis is missing")
  for _, name in ipairs(CRUSHERS) do
    local prototype = data.raw["assembling-machine"] and data.raw["assembling-machine"][name]
    assert(prototype, "assembling-machine/" .. name .. " is missing")
    assert(
      not surface_allowed(prototype, nauvis.surface_properties),
      name .. " surface conditions ("
        .. describe_conditions(prototype)
        .. ") allow Nauvis"
    )
  end
end)
