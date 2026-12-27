-- Runtime tests for satellite radar / nav beacons.
--
-- Nav beacons are only registered when a radar is built on a space platform
-- (`surface.platform ~= nil`). Planet placement is deliberately inert in
-- scripts/nav-beacon.lua. The headless FUnit scenario has no players, but it
-- can create space platforms and script-build radars, which exercises the real
-- registration, update-tick and destruction handlers.
local runner = require("__funit__.test_runner")
local helpers = require("__planet-muluna-funit__.tests.helpers")

local RADAR = "muluna-satellite-radar"
local STARTER_PACK = "space-platform-starter-pack"

local function count_entries(tbl)
  local count = 0
  for _ in pairs(tbl or {}) do
    count = count + 1
  end
  return count
end

local function nav_keys()
  local keys = {}
  for key in pairs(helpers.storage().nav_beacons or {}) do
    keys[key] = true
  end
  return keys
end

local function snapshot()
  local storage = helpers.storage()
  return {
    nav_beacons = count_entries(storage.nav_beacons),
    nav_surfaces = count_entries(storage.nav_surfaces),
    beaconed_platforms = count_entries(storage.beaconed_platforms),
    nav_beacons_other = count_entries(storage.nav_beacons_other),
    has_nav_beacons = storage.has_nav_beacons,
  }
end

local function assert_snapshot(before, message)
  local after = snapshot()
  runner.assert(
    after.nav_beacons == before.nav_beacons,
    message
      .. ": storage.nav_beacons changed from "
      .. before.nav_beacons
      .. " to "
      .. after.nav_beacons
  )
  runner.assert(
    after.nav_surfaces == before.nav_surfaces,
    message
      .. ": storage.nav_surfaces changed from "
      .. before.nav_surfaces
      .. " to "
      .. after.nav_surfaces
  )
  runner.assert(
    after.beaconed_platforms == before.beaconed_platforms,
    message
      .. ": storage.beaconed_platforms changed from "
      .. before.beaconed_platforms
      .. " to "
      .. after.beaconed_platforms
  )
  runner.assert(
    after.nav_beacons_other == before.nav_beacons_other,
    message
      .. ": storage.nav_beacons_other changed from "
      .. before.nav_beacons_other
      .. " to "
      .. after.nav_beacons_other
  )
  runner.assert(
    after.has_nav_beacons == before.has_nav_beacons,
    message
      .. ": storage.has_nav_beacons changed from "
      .. tostring(before.has_nav_beacons)
      .. " to "
      .. tostring(after.has_nav_beacons)
  )
  return after
end

local function clean_areas()
  -- Remove any temporary surfaces or platforms left by an earlier failed run.
  local stale_surfaces = {}
  for _, surface in pairs(game.surfaces) do
    if surface.name:find("^funit%-nav%-", 1) then
      table.insert(stale_surfaces, surface)
    end
  end
  for _, surface in pairs(stale_surfaces) do
    pcall(game.delete_surface, surface)
  end

  local stale_platforms = {}
  for _, force in pairs(game.forces) do
    for _, platform in pairs(force.platforms) do
      if platform.name:find("^funit%-nav%-", 1) then
        table.insert(stale_platforms, platform)
      end
    end
  end
  for _, platform in pairs(stale_platforms) do
    pcall(function()
      platform.destroy()
    end)
  end

  pcall(helpers.reset_test_areas)
end

local function with_clean_areas(fn)
  clean_areas()
  local ok, err = pcall(fn)
  clean_areas()
  if not ok then
    error(err, 0)
  end
end

local function create_platform(name)
  runner.assert(
    prototypes.item[STARTER_PACK],
    STARTER_PACK .. " item prototype is missing; cannot create a space platform"
  )
  local platform = game.forces.player.create_space_platform({
    name = name,
    planet = "nauvis",
    starter_pack = { name = STARTER_PACK, quality = "normal" },
  })
  runner.assert(platform and platform.valid, "could not create space platform " .. name)
  platform.apply_starter_pack(true)
  runner.assert(
    platform.surface and platform.surface.valid,
    "space platform " .. name .. " has no surface after applying its starter pack"
  )
  runner.assert(platform.hub and platform.hub.valid, "space platform " .. name .. " has no hub")
  return platform
end

local function destroy_platform(platform)
  if platform and platform.valid then
    pcall(function()
      platform.destroy()
    end)
  end
end

local function build_platform_radar(platform, quality)
  local before = nav_keys()
  local position = { x = 0, y = 0 }

  platform.surface.create_entity({
    name = RADAR,
    position = position,
    force = "player",
    raise_built = true,
    quality = quality,
  })

  local storage = helpers.storage()
  local new_keys = {}
  for key in pairs(storage.nav_beacons or {}) do
    if not before[key] then
      new_keys[#new_keys + 1] = key
    end
  end
  table.sort(new_keys)
  runner.assert(
    #new_keys == 1,
    "expected exactly one new nav beacon registration on "
      .. platform.name
      .. ", got "
      .. #new_keys
  )

  local key = new_keys[1]
  local beacon = storage.nav_beacons[key]
  runner.assert(beacon and beacon.valid, "registered nav beacon " .. tostring(key) .. " is not valid")
  runner.assert(beacon.name == RADAR, "registered nav beacon is not " .. RADAR)
  runner.assert(beacon.unit_number == key, "nav beacon storage key does not match its unit number")
  runner.assert(
    beacon.surface.platform and beacon.surface.platform.index == platform.index,
    "registered nav beacon is not on platform " .. platform.name
  )
  local connectors = beacon.get_wire_connectors(true)
  runner.assert(
    connectors[defines.wire_connector_id.circuit_red],
    "registered nav beacon has no red circuit wire connector"
  )
  runner.assert(
    connectors[defines.wire_connector_id.circuit_green],
    "registered nav beacon has no green circuit wire connector"
  )
  return key, beacon
end

---Create a platform radar without raising a build event, so a test can drive
---`built_nav_beacon` with the exact blueprint tags a real build would pass.
local function create_unregistered_platform_radar(platform)
  local radar = platform.surface.create_entity({
    name = RADAR,
    position = { x = 0, y = 0 },
    force = "player",
    raise_built = false,
  })
  runner.assert(
    radar and radar.valid,
    "could not create an unregistered platform radar on " .. platform.name
  )
  return radar
end

local function assert_nav_status(beacon, enabled)
  local status = beacon.custom_status
  if enabled then
    runner.assert(status == nil, "enabled nav beacon should not have a custom status")
    runner.assert(
      beacon.disabled_by_script == false,
      "enabled nav beacon should not be disabled_by_script"
    )
  else
    runner.assert(status, "disabled nav beacon has no custom status")
    runner.assert(
      status.diode == defines.entity_status_diode.red,
      "disabled nav beacon status should have a red diode"
    )
    runner.assert(
      status.label and status.label[1] == "custom-status.muluna-satellite-radar-scanning-disabled",
      "disabled nav beacon status should be the scanning-disabled status"
    )
    runner.assert(
      beacon.disabled_by_script == true,
      "disabled nav beacon should be disabled_by_script"
    )
  end
end

local function assert_planet_radar_is_inert(surface, area, expected_planet)
  local center = helpers.center(area)
  local position = { x = center.x - 20, y = center.y - 20 }
  local before = snapshot()

  local radar = helpers.entity_at(surface, RADAR, position)
  runner.assert(radar and radar.valid, "could not create " .. RADAR .. " on " .. expected_planet)
  runner.assert(radar.name == RADAR, "created entity is not " .. RADAR)
  runner.assert(
    radar.surface.planet and radar.surface.planet.name == expected_planet,
    "radar was created on the wrong planet: " .. tostring(radar.surface.planet and radar.surface.planet.name)
  )

  -- The radar prototype has a gravity surface condition (0..0). A real planet
  -- build is therefore rejected even though script creation succeeds.
  local placeable = surface.can_place_entity({
    name = RADAR,
    position = position,
    force = "player",
  })
  runner.assert(
    not placeable,
    "surface conditions unexpectedly allow " .. RADAR .. " on " .. expected_planet
  )

  local storage = helpers.storage()
  runner.assert(
    storage.nav_beacons[radar.unit_number] == nil,
    "planet radar was registered in storage.nav_beacons (unit_number "
      .. tostring(radar.unit_number)
      .. ")"
  )
  runner.assert(
    storage.nav_surfaces[radar.unit_number] == nil,
    "planet radar was registered in storage.nav_surfaces"
  )
  assert_snapshot(before, "building " .. RADAR .. " on " .. expected_planet)

  local ok, err = pcall(function()
    radar.destroy({ raise_destroy = true })
  end)
  runner.assert(ok, "destroying " .. RADAR .. " on " .. expected_planet .. " errored: " .. tostring(err))
  runner.assert(not radar.valid, "radar still valid after destroy")
  assert_snapshot(before, "destroying " .. RADAR .. " on " .. expected_planet)
end

runner.test("nav beacon storage tables are initialized", function()
  local storage = helpers.storage()
  runner.assert(type(storage.nav_beacons) == "table", "storage.nav_beacons is not a table")
  runner.assert(type(storage.nav_surfaces) == "table", "storage.nav_surfaces is not a table")
  runner.assert(type(storage.beaconed_platforms) == "table", "storage.beaconed_platforms is not a table")
  runner.assert(type(storage.nav_beacons_other) == "table", "storage.nav_beacons_other is not a table")
  runner.assert(type(storage.has_nav_beacons) == "boolean", "storage.has_nav_beacons is not a boolean")
  runner.assert(
    type(storage.nav_beacon_players) == "table",
    "storage.nav_beacon_players is not a table; the update tick would index nil"
  )
end)

runner.test("radar on Muluna is not registered as a nav beacon", function()
  with_clean_areas(function()
    assert_planet_radar_is_inert(helpers.get_muluna(), helpers.muluna_area(), "muluna")
  end)
end)

runner.test("radar on Nauvis is not registered as a nav beacon", function()
  with_clean_areas(function()
    assert_planet_radar_is_inert(helpers.get_nauvis(), helpers.nauvis_area(), "nauvis")
  end)
end)

runner.test("space platform radar registers and survives the nav beacon update tick", function()
  clean_areas()
  local before = snapshot()
  local platform = create_platform("funit-nav-platform-single")

  local key, beacon = build_platform_radar(platform)
  local storage = helpers.storage()
  runner.assert(storage.has_nav_beacons == true, "building a platform radar did not set has_nav_beacons")
  runner.assert(
    storage.nav_surfaces[key] ~= nil,
    "registered nav beacon has no entry in storage.nav_surfaces"
  )
  if platform.space_location then
    runner.assert(
      storage.nav_surfaces[key] == platform.space_location,
      "storage.nav_surfaces does not match the platform's space location"
    )
  end
  local platform_beacon = storage.beaconed_platforms[platform.index]
  runner.assert(platform_beacon, "platform is not recorded in storage.beaconed_platforms")
  runner.assert(
    platform_beacon.unit_number == key,
    "storage.beaconed_platforms points at the wrong entity"
  )
  local beacon_settings = storage.nav_beacons_other[key]
  runner.assert(beacon_settings, "registered nav beacon has no settings entry")
  runner.assert(
    beacon_settings.gui and beacon_settings.gui.enabled == true,
    "registered nav beacon is not enabled by default"
  )

  local unit_number = beacon.unit_number
  local scan_area = helpers.funit_call("get_nav_scan_area", unit_number)
  runner.assert(
    scan_area == 100,
    "nav scan size should use scan_area (100), got " .. tostring(scan_area)
      .. "; the runtime scan path may be using energy_per_scan"
  )
  local energy_before
  local energy_is_writable = pcall(function()
    beacon.energy = 1234567
    energy_before = beacon.energy
  end)

  -- The update handler runs every nav-beacon-update-ticks (60 by default).
  -- There are no players to scan for, so a registered beacon must stay valid
  -- and keep its energy. Wait for the real interval instead of a hardcoded
  -- tick count so this keeps testing the update path if the setting changes.
  local update_ticks = math.floor(settings.startup["nav-beacon-update-ticks"].value)
  runner.after_n_ticks_do(update_ticks + 5, function()
    local callback_ok, callback_err = pcall(function()
      local current = helpers.storage()
      local current_beacon = current.nav_beacons[unit_number]
      runner.assert(current_beacon, "the update tick removed the registered nav beacon")
      runner.assert(current_beacon.valid, "the registered nav beacon became invalid during the update tick")
      runner.assert(current.has_nav_beacons == true, "the update tick cleared has_nav_beacons")
      if energy_is_writable then
        -- The radar has a 1 MW passive draw, but no player was in remote view
        -- to trigger a scan. The drain must stay far below one scan's cost
        -- (platform-power-consumption MJ in this profile).
        local scan_cost = settings.startup["platform-power-consumption"].value * 1e6
        runner.assert(
          energy_before - current_beacon.energy < scan_cost / 2,
          "nav beacon spent scan-level energy without a player to drive a scan: "
            .. tostring(energy_before)
            .. " -> "
            .. tostring(current_beacon.energy)
        )
      end

      local destroy_ok, destroy_err = pcall(function()
        current_beacon.destroy({ raise_destroy = true })
      end)
      runner.assert(destroy_ok, "destroying the platform nav beacon errored: " .. tostring(destroy_err))
      local after = helpers.storage()
      runner.assert(after.nav_beacons[unit_number] == nil, "destroyed nav beacon is still registered")
      runner.assert(after.nav_surfaces[unit_number] == nil, "destroyed nav beacon still has a nav surface")
      runner.assert(
        after.beaconed_platforms[platform.index] == nil,
        "destroyed nav beacon still has a beaconed platform entry"
      )
      assert_snapshot(before, "registering and destroying a platform nav beacon")
    end)

    destroy_platform(platform)
    clean_areas()
    if not callback_ok then
      error(callback_err, 0)
    end
  end)
end)

runner.test("nav beacon status follows the tile revealing setting", function()
  clean_areas()
  local platform = create_platform("funit-nav-platform-status")
  local key, beacon = build_platform_radar(platform)

  assert_nav_status(beacon, true)

  local disable_ok = helpers.funit_call("set_nav_beacon_enabled", key, false)
  runner.assert(disable_ok, "could not disable the nav beacon")
  assert_nav_status(beacon, false)

  local enable_ok = helpers.funit_call("set_nav_beacon_enabled", key, true)
  runner.assert(enable_ok, "could not re-enable the nav beacon")
  assert_nav_status(beacon, true)

  local destroy_ok, destroy_err = pcall(function()
    beacon.destroy({ raise_destroy = true })
  end)
  runner.assert(destroy_ok, "destroying the status-test nav beacon errored: " .. tostring(destroy_err))
  runner.assert(helpers.storage().nav_beacons[key] == nil, "destroyed status-test nav beacon is still registered")

  destroy_platform(platform)
  clean_areas()
end)

runner.test("empty blueprint tags store a boolean nav beacon toggle", function()
  -- Regression: a build event can carry an empty `tags` table (for example when
  -- pasting a blueprint saved without bplib settings). The old code copied
  -- `tags.enabled` (nil) into storage, and opening the radar GUI then passed nil
  -- to the checkbox `state` field, which Factorio requires to be a boolean:
  -- "Key 'state' not found in property tree at ROOT".
  clean_areas()
  local before = snapshot()
  local platform = create_platform("funit-nav-platform-empty-tags")
  local radar = create_unregistered_platform_radar(platform)

  helpers.funit_call("build_nav_beacon", radar, {})

  local storage = helpers.storage()
  local beacon = storage.beaconed_platforms[platform.index]
  runner.assert(beacon and beacon.valid, "build_nav_beacon did not register the platform beacon")
  local settings = storage.nav_beacons_other[beacon.unit_number]
  runner.assert(settings and settings.gui, "registered nav beacon has no GUI settings")
  runner.assert(
    type(settings.gui.enabled) == "boolean",
    "empty blueprint tags stored gui.enabled as "
      .. type(settings.gui.enabled)
      .. "; the radar GUI requires a boolean checkbox state"
  )
  runner.assert(settings.gui.enabled == true, "empty blueprint tags should leave the radar enabled")
  assert_nav_status(beacon, true)

  beacon.destroy({ raise_destroy = true })
  destroy_platform(platform)
  clean_areas()
  assert_snapshot(before, "building a platform radar with empty blueprint tags")
end)

runner.test("nav beacon toggle uses blueprint tags only when they are boolean", function()
  clean_areas()
  local before = snapshot()

  local platform = create_platform("funit-nav-platform-tags-disabled")
  local radar = create_unregistered_platform_radar(platform)
  helpers.funit_call("build_nav_beacon", radar, { enabled = false })
  local beacon = helpers.storage().beaconed_platforms[platform.index]
  runner.assert(beacon and beacon.valid, "build_nav_beacon did not register the disabled beacon")
  local settings = helpers.storage().nav_beacons_other[beacon.unit_number]
  runner.assert(settings and settings.gui, "disabled nav beacon has no GUI settings")
  runner.assert(settings.gui.enabled == false, "enabled = false blueprint tag did not disable the radar")
  assert_nav_status(beacon, false)
  beacon.destroy({ raise_destroy = true })
  destroy_platform(platform)

  -- Blueprint tags can hold numbers and strings. A malformed value must fall
  -- back to the enabled default instead of reaching the checkbox as-is.
  local malformed_platform = create_platform("funit-nav-platform-tags-malformed")
  local malformed_radar = create_unregistered_platform_radar(malformed_platform)
  helpers.funit_call("build_nav_beacon", malformed_radar, { enabled = "false" })
  local malformed_beacon = helpers.storage().beaconed_platforms[malformed_platform.index]
  runner.assert(
    malformed_beacon and malformed_beacon.valid,
    "build_nav_beacon did not register the malformed-tag beacon"
  )
  local malformed_settings = helpers.storage().nav_beacons_other[malformed_beacon.unit_number]
  runner.assert(
    malformed_settings and type(malformed_settings.gui.enabled) == "boolean",
    "a non-boolean blueprint tag stored gui.enabled as "
      .. type(malformed_settings and malformed_settings.gui.enabled)
  )
  runner.assert(
    malformed_settings.gui.enabled == true,
    "a non-boolean blueprint tag should leave the radar enabled"
  )
  assert_nav_status(malformed_beacon, true)
  malformed_beacon.destroy({ raise_destroy = true })
  destroy_platform(malformed_platform)

  clean_areas()
  assert_snapshot(before, "building platform radars with blueprint tags")
end)

runner.test("invalid nav beacon storage with a removed navigation surface does not crash", function()
  -- Regression for the on_nth_tick crash reported after updating a save:
  -- "LuaEntity API call when LuaEntity was invalid" in scripts/nav-beacon.lua.
  -- The update tick read beacon.surface before checking beacon.valid when the
  -- recorded navigation surface had also been removed. The update tick only
  -- runs this branch for a player in remote view, so pass the invalid stale
  -- beacon to the same handler directly.
  clean_areas()
  local before = snapshot()
  runner.assert(
    before.nav_beacons == 0,
    "nav beacon storage was not empty before the invalid-storage test"
  )

  local platform = create_platform("funit-nav-platform-invalid-storage")
  local key, beacon = build_platform_radar(platform)
  runner.assert(beacon.valid, "invalid-storage test radar is not valid")

  local probe = helpers.entity_at(
    helpers.get_nauvis(),
    "wooden-chest",
    helpers.center(helpers.nauvis_area())
  )
  runner.assert(probe and probe.valid, "could not create the invalid-storage probe entity")

  local ok, err = pcall(function()
    local call_ok, call_err = pcall(function()
      helpers.funit_call("handle_invalid_nav_surface", key, probe)
    end)
    runner.assert(
      call_ok,
      "invalid nav beacon storage crashed instead of being cleared: " .. tostring(call_err)
    )

    -- Recovering must rebuild tracking from the radar that still exists, so a
    -- valid beacon is registered again with a valid surface.
    local after = helpers.storage()
    local rebuilt = after.nav_beacons[key]
    runner.assert(rebuilt and rebuilt.valid, "recovery did not re-register the valid nav beacon")
    runner.assert(after.nav_surfaces[key] ~= nil, "recovery did not restore the nav surface")
    runner.assert(
      after.beaconed_platforms[platform.index] ~= nil,
      "recovery did not restore the beaconed platform entry"
    )
    runner.assert(after.has_nav_beacons == true, "recovery left has_nav_beacons false")
  end)

  -- Clean up even when the regression assertion above fails, so one stale test
  -- cannot break the sparse-key test that follows it.
  if beacon and beacon.valid then
    pcall(function()
      beacon.destroy({ raise_destroy = true })
    end)
  end
  destroy_platform(platform)
  clean_areas()
  if not ok then
    error(err, 0)
  end
  assert_snapshot(before, "recovering from invalid nav beacon storage")
end)

runner.test("configuration change rebuilds navigation beacon storage from stale references", function()
  -- Regression for #553: the configuration-changed cleanup was registered with
  -- script.on_configuration_changed directly, and finalize_events registers its
  -- own on_configuration_changed handler afterwards, replacing it. After a
  -- prototype change invalidated the saved radar references, the stale storage
  -- survived the version update and the radar still on the platform was not
  -- tracked again until a player entered remote view.
  clean_areas()
  local before = snapshot()
  local stale_key = 999999999
  local platform = create_platform("funit-nav-platform-config-change")
  local replacement
  local test_ok, test_err = pcall(function()
    replacement = create_unregistered_platform_radar(platform)
    runner.assert(replacement and replacement.valid, "could not create the replacement platform radar")
    local replacement_key = replacement.unit_number
    runner.assert(
      helpers.storage().nav_beacons[replacement_key] == nil,
      "the replacement radar was unexpectedly registered before the configuration change"
    )

    local probe = helpers.entity_at(
      helpers.get_nauvis(),
      "wooden-chest",
      helpers.center(helpers.nauvis_area())
    )
    runner.assert(probe and probe.valid, "could not create the stale-reference probe entity")
    helpers.funit_call("set_stale_nav_beacon", stale_key, probe)
    runner.assert(
      helpers.storage().nav_surfaces[stale_key] ~= nil,
      "the stale nav surface marker was not stored"
    )

    local result = helpers.funit_call("probe_configuration_changed")
    runner.assert(
      result.ok,
      "running the configuration-changed handlers errored (#553): " .. tostring(result.error)
    )
    runner.assert(result.count > 0, "no configuration-changed handlers were registered")

    local after = helpers.storage()
    runner.assert(
      after.nav_surfaces[stale_key] == nil,
      "the stale nav surface survived the configuration change"
    )
    local rebuilt = after.nav_beacons[replacement_key]
    runner.assert(
      rebuilt and rebuilt.valid,
      "the configuration change did not re-register the valid radar on " .. platform.name
    )
    runner.assert(
      after.nav_surfaces[replacement_key] ~= nil,
      "the re-registered radar has no nav surface"
    )
    runner.assert(
      after.beaconed_platforms[platform.index]
        and after.beaconed_platforms[platform.index].unit_number == replacement_key,
      "the re-registered radar is not recorded as the platform beacon"
    )
    runner.assert(after.has_nav_beacons == true, "has_nav_beacons is false after re-registering the radar")
  end)

  if replacement and replacement.valid then
    pcall(function()
      replacement.destroy({ raise_destroy = true })
    end)
  end
  -- If the stale storage survived (the failing case), clear it so later tests
  -- start from an empty storage table.
  if helpers.storage().nav_surfaces[stale_key] ~= nil then
    local probe = helpers.entity_at(
      helpers.get_nauvis(),
      "wooden-chest",
      helpers.center(helpers.nauvis_area())
    )
    if probe and probe.valid then
      helpers.funit_call("handle_invalid_nav_surface", stale_key, probe)
    end
  end
  destroy_platform(platform)
  clean_areas()
  if not test_ok then
    error(test_err, 0)
  end
  assert_snapshot(before, "recovering stale nav beacon storage on a configuration change")
end)

runner.test("destroying the lower unit number of two nav beacons leaves the other registered", function()
  -- Regression for sparse, unit-number-keyed beacon storage. Unit numbers are
  -- not sequential, so removing the lower key must not remove or invalidate
  -- the higher-keyed beacon.
  clean_areas()
  local platform_lower = create_platform("funit-nav-platform-lower")
  local platform_upper = create_platform("funit-nav-platform-upper")

  local lower_key = build_platform_radar(platform_lower)
  -- Consume a unit number between the two beacons so the storage keys are
  -- unambiguously sparse, not merely sequential.
  local filler = helpers.entity_at(helpers.get_nauvis(), "wooden-chest", helpers.center(helpers.nauvis_area()))
  runner.assert(filler and filler.valid, "could not create a filler entity between nav beacons")
  local upper_key = build_platform_radar(platform_upper)
  runner.assert(
    upper_key > lower_key + 1,
    "nav beacon unit numbers are not sparse ("
      .. tostring(lower_key)
      .. ", "
      .. tostring(upper_key)
      .. ")"
  )
  filler.destroy({ raise_destroy = true })

  local before_destroy = helpers.storage()
  local lower = before_destroy.nav_beacons[lower_key]
  local upper = before_destroy.nav_beacons[upper_key]
  runner.assert(lower and lower.valid, "lower nav beacon is missing before destroy")
  runner.assert(upper and upper.valid, "upper nav beacon is missing before destroy")

  local ok, err = pcall(function()
    lower.destroy({ raise_destroy = true })
  end)
  runner.assert(ok, "destroying the lower nav beacon errored: " .. tostring(err))

  local after = helpers.storage()
  runner.assert(after.nav_beacons[lower_key] == nil, "lower nav beacon is still registered")
  runner.assert(after.nav_surfaces[lower_key] == nil, "lower nav beacon still has a nav surface")
  runner.assert(
    after.beaconed_platforms[platform_lower.index] == nil,
    "lower platform still has a beaconed platform entry"
  )
  runner.assert(
    after.nav_beacons_other[lower_key] == nil,
    "lower nav beacon still has a settings entry"
  )
  runner.assert(
    after.nav_beacons_other[upper_key] ~= nil,
    "destroying the lower key removed the higher-keyed beacon's settings"
  )

  local remaining = after.nav_beacons[upper_key]
  runner.assert(remaining, "destroying the lower key removed the higher-keyed nav beacon")
  runner.assert(remaining.valid, "the remaining nav beacon was invalidated")
  runner.assert(remaining.unit_number == upper_key, "the remaining nav beacon changed identity")
  runner.assert(
    after.nav_surfaces[upper_key] ~= nil,
    "the remaining nav beacon lost its nav surface"
  )
  local upper_platform_beacon = after.beaconed_platforms[platform_upper.index]
  runner.assert(upper_platform_beacon, "the upper platform lost its beaconed platform entry")
  runner.assert(
    upper_platform_beacon.unit_number == upper_key,
    "the upper platform points at the wrong beacon"
  )

  -- Regression: scripts/nav-beacon.lua must not use #storage.nav_beacons to
  -- decide whether any beacon remains, because Lua's length operator is
  -- undefined for sparse unit-number keys.
  runner.assert(
    after.has_nav_beacons == true,
    "has_nav_beacons was cleared while nav beacon " .. tostring(upper_key) .. " is still registered"
  )

  local destroy_ok, destroy_err = pcall(function()
    remaining.destroy({ raise_destroy = true })
  end)
  runner.assert(destroy_ok, "destroying the remaining nav beacon errored: " .. tostring(destroy_err))
  local final = helpers.storage()
  runner.assert(count_entries(final.nav_beacons) == 0, "nav beacon storage is not empty after destroying both beacons")
  runner.assert(
    count_entries(final.nav_surfaces) == 0,
    "nav surface storage is not empty after destroying both beacons"
  )
  runner.assert(
    count_entries(final.beaconed_platforms) == 0,
    "beaconed platform storage is not empty after destroying both beacons"
  )
  runner.assert(final.has_nav_beacons == false, "has_nav_beacons is still true with no nav beacons")

  destroy_platform(platform_lower)
  destroy_platform(platform_upper)
  clean_areas()
end)

runner.test("scan energy and scan area scale with quality", function()
  local prototype = prototypes.entity[RADAR]
  runner.assert(prototype, RADAR .. " entity prototype is missing")

  local fields = prototype.custom_tooltip_fields
  runner.assert(fields and #fields >= 2, RADAR .. " does not expose the scan tooltip fields")

  local energy_field = fields[1]
  local size_field = fields[2]
  local has_quality_values = next(energy_field.quality_values or {}) ~= nil
    and next(size_field.quality_values or {}) ~= nil

  if not script.active_mods["quality"] then
    -- The engine always exposes normal and quality-unknown values. Without the
    -- quality mod no real quality tier may be advertised.
    local allowed = { normal = true, ["quality-unknown"] = true }
    for key in pairs(energy_field.quality_values or {}) do
      runner.assert(
        allowed[key],
        "quality is disabled but the radar tooltip advertises " .. tostring(key) .. " scan values"
      )
    end
    for key in pairs(size_field.quality_values or {}) do
      runner.assert(
        allowed[key],
        "quality is disabled but the radar tooltip advertises " .. tostring(key) .. " scan values"
      )
    end
    return
  end

  runner.assert(
    has_quality_values,
    "quality is enabled but the radar tooltip has no per-quality scan values"
  )

  local radar_data = prototypes.mod_data[RADAR].data
  local base = radar_data.entities[RADAR]
  runner.assert(base, RADAR .. " is missing from the satellite radar mod-data")

  local function quality_value(field, quality)
    local entry = field.quality_values[quality]
    runner.assert(entry, "missing " .. quality .. " value for " .. tostring(field.name))
    return tonumber(entry[2] or entry[1])
  end

  local checked = 0
  for quality_name, quality in pairs(prototypes.quality) do
    if
      quality_name ~= "quality-unknown"
      and energy_field.quality_values[quality_name]
      and size_field.quality_values[quality_name]
    then
      local level = quality.level
      local expected_energy = tonumber(string.format("%.0f", base.energy_per_scan / (1 + 0.3 * level)))
      local expected_size = tonumber(string.format("%.0f", base.scan_area * (1 + 0.3 * level)))

      runner.assert(
        quality_value(energy_field, quality_name) == expected_energy,
        "scan energy for "
          .. quality_name
          .. " is "
          .. tostring(quality_value(energy_field, quality_name))
          .. ", expected "
          .. tostring(expected_energy)
          .. " (quality level "
          .. tostring(level)
          .. ")"
      )
      runner.assert(
        quality_value(size_field, quality_name) == expected_size,
        "scan area for "
          .. quality_name
          .. " is "
          .. tostring(quality_value(size_field, quality_name))
          .. ", expected "
          .. tostring(expected_size)
          .. " (quality level "
          .. tostring(level)
          .. ")"
      )
      checked = checked + 1
    end
  end

  runner.assert(checked >= 2, "fewer than two qualities had scan tooltip values")
  runner.assert(
    energy_field.quality_values["uncommon"] ~= nil and size_field.quality_values["uncommon"] ~= nil,
    "quality is enabled but the radar tooltip has no uncommon scan values"
  )
  runner.assert(
    quality_value(energy_field, "uncommon") < quality_value(energy_field, "normal"),
    "uncommon scan energy is not lower than normal"
  )
  runner.assert(
    quality_value(size_field, "uncommon") > quality_value(size_field, "normal"),
    "uncommon scan area is not larger than normal"
  )
end)

-------------------------------------------------------------------------------
-- Per-player update tick
-------------------------------------------------------------------------------
-- The update tick only runs the per-player branch for a player in remote view,
-- which the headless scenario cannot create. `probe_nav_beacon_player` drives
-- the same production handler with a stub player that records alert calls, so
-- the alert and scan decisions are covered.

---Create `count` platforms at nauvis, each with a registered radar.
local function with_platform_radars(count, prefix, fn)
  clean_areas()
  helpers.get_muluna()
  local platforms = {}
  local keys = {}
  local ok, err = pcall(function()
    for index = 1, count do
      local platform = create_platform(prefix .. "-" .. index)
      platforms[index] = platform
      keys[index] = build_platform_radar(platform)
    end
    fn(platforms, keys)
  end)
  -- Destroy the radars explicitly so their storage entries are gone before the
  -- next test starts; platform deletion is scheduled and would leave them
  -- registered for a tick.
  for index = 1, count do
    local beacon = keys[index] and helpers.storage().nav_beacons[keys[index]]
    if beacon and beacon.valid then
      pcall(function()
        beacon.destroy({ raise_destroy = true })
      end)
    end
  end
  for index = 1, count do
    destroy_platform(platforms[index])
  end
  clean_areas()
  if not ok then
    error(err, 0)
  end
end

runner.test("nav beacon update removes the player alert once for all non-matching radars", function()
  -- Regression: the update loop called remove_alert once per tracked radar that
  -- did not match the player's surface, so the cost grew with the number of
  -- radars even though a single call clears every alert with that icon.
  with_platform_radars(2, "funit-nav-alert", function(platforms)
    local registered = count_entries(helpers.storage().nav_surfaces)
    runner.assert(
      registered >= 2,
      "expected at least two registered nav surfaces, got " .. registered
    )

    -- A remote-view player at Muluna matches neither radar (both are at nauvis).
    local result = helpers.funit_call("probe_nav_beacon_player", "muluna")
    runner.assert(result.ok, "update_player_nav_beacon errored: " .. tostring(result.error))
    runner.assert(result.added == 0, "an alert was added for a non-matching radar")
    runner.assert(
      result.removed == 1,
      "the alert was removed " .. result.removed .. " times for " .. registered
        .. " non-matching nav surfaces; one remove_alert call clears every alert with the icon"
    )
  end)
end)

runner.test("nav beacon update adds one alert and charges one scan for a matching radar", function()
  with_platform_radars(1, "funit-nav-scan", function(platforms, keys)
    local unit_number = keys[1]
    local beacon = helpers.storage().nav_beacons[unit_number]
    runner.assert(beacon and beacon.valid, "the radar was not registered as a nav beacon")
    -- Platforms are created at nauvis, so the beacon's recorded nav surface is
    -- nauvis. A remote-view player on nauvis is the matching case.
    runner.assert(
      helpers.storage().nav_surfaces[unit_number].name == "nauvis",
      "expected the radar's nav surface to be nauvis"
    )

    local cost = helpers.funit_call("get_nav_energy_cost", unit_number)
    runner.assert(type(cost) == "number" and cost > 0, "scan energy cost is not a positive number")
    beacon.energy = 3 * cost
    local energy_before = beacon.energy

    local result = helpers.funit_call("probe_nav_beacon_player", "nauvis")
    runner.assert(result.ok, "update_player_nav_beacon errored: " .. tostring(result.error))
    runner.assert(result.added == 1, "the scan alert was added " .. result.added .. " times, expected 1")
    runner.assert(result.removed == 0, "the alert was removed for a matching radar")
    runner.assert(
      result.alert_entity == unit_number,
      "the alert points at unit number " .. tostring(result.alert_entity)
        .. ", expected " .. tostring(unit_number)
    )
    runner.assert(
      math.abs((energy_before - beacon.energy) - cost) < 1e-6,
      "one scan charged " .. tostring(energy_before - beacon.energy)
        .. " energy, expected " .. tostring(cost)
    )
  end)
end)

runner.test("nav beacon scan energy is computed once per radar and quality", function()
  -- Regression: the per-scan energy used helpers.evaluate_expression and
  -- util.parse_energy on every scan. It only depends on the radar name and
  -- quality level, so it is cached.
  with_platform_radars(1, "funit-nav-cost", function(platforms, keys)
    local unit_number = keys[1]
    local beacon = helpers.storage().nav_beacons[unit_number]
    runner.assert(beacon and beacon.valid, "the radar was not registered as a nav beacon")

    helpers.funit_call("reset_nav_energy_cost_cache")
    local cost = helpers.funit_call("get_nav_energy_cost", unit_number)
    runner.assert(type(cost) == "number" and cost > 0, "scan energy cost is not a positive number")
    runner.assert(
      helpers.funit_call("get_nav_energy_cost_stats").computations == 1,
      "the first scan cost lookup did not compute exactly once"
    )

    beacon.energy = 3 * cost
    helpers.funit_call("probe_nav_beacon_player", "nauvis")
    helpers.funit_call("probe_nav_beacon_player", "nauvis")

    local stats = helpers.funit_call("get_nav_energy_cost_stats")
    runner.assert(
      stats.computations == 1,
      "the scan cost was computed " .. stats.computations
        .. " times across three lookups; it should be cached per radar and quality"
    )
  end)
end)

runner.test("nav beacon update does nothing while no radar is registered", function()
  -- The update tick used to return early when storage.has_nav_beacons was false
  -- and must keep doing nothing: no alert is added or removed.
  clean_areas()
  runner.assert(count_entries(helpers.storage().nav_beacons) == 0, "a nav beacon is still registered")
  runner.assert(helpers.storage().has_nav_beacons == false, "has_nav_beacons is still set")

  local result = helpers.funit_call("probe_nav_beacon_player", "nauvis")
  runner.assert(result.ok, "the update errored with no beacons: " .. tostring(result.error))
  runner.assert(result.added == 0, "an alert was added without a registered radar")
  runner.assert(result.removed == 0, "an alert was removed without a registered radar")
end)

runner.test("nav beacon scan ignores a radar owned by another force", function()
  with_platform_radars(1, "funit-nav-force", function(platforms, keys)
    local unit_number = keys[1]
    local beacon = helpers.storage().nav_beacons[unit_number]
    local cost = helpers.funit_call("get_nav_energy_cost", unit_number)
    beacon.energy = 3 * cost
    local energy_before = beacon.energy

    local result = helpers.funit_call("probe_nav_beacon_player", "nauvis", { force = "enemy" })
    runner.assert(result.ok, "the update errored for another force: " .. tostring(result.error))
    runner.assert(result.added == 0, "an alert was added for another force's radar")
    runner.assert(result.removed == 1, "the alert was not cleared for another force's radar")
    runner.assert(
      math.abs(beacon.energy - energy_before) < 1e-6,
      "another force's radar was charged for the scan"
    )
  end)
end)

runner.test("nav beacon scan still runs when the alert setting is off", function()
  with_platform_radars(1, "funit-nav-display", function(platforms, keys)
    local unit_number = keys[1]
    local beacon = helpers.storage().nav_beacons[unit_number]
    local cost = helpers.funit_call("get_nav_energy_cost", unit_number)
    beacon.energy = 3 * cost
    local energy_before = beacon.energy

    local result = helpers.funit_call("probe_nav_beacon_player", "nauvis", { display_alert = false })
    runner.assert(result.ok, "the update errored: " .. tostring(result.error))
    runner.assert(result.added == 0, "an alert was added while the alert setting is off")
    runner.assert(result.removed == 0, "an alert was removed for a matching radar")
    runner.assert(
      math.abs((energy_before - beacon.energy) - cost) < 1e-6,
      "the scan did not run while the alert setting is off"
    )
  end)
end)

runner.test("nav beacon with scanning disabled is announced but not charged", function()
  with_platform_radars(1, "funit-nav-disabled", function(platforms, keys)
    local unit_number = keys[1]
    runner.assert(helpers.funit_call("set_nav_beacon_enabled", unit_number, false), "could not disable the radar")
    local beacon = helpers.storage().nav_beacons[unit_number]
    local cost = helpers.funit_call("get_nav_energy_cost", unit_number)
    beacon.energy = 3 * cost
    local energy_before = beacon.energy

    local result = helpers.funit_call("probe_nav_beacon_player", "nauvis")
    runner.assert(result.ok, "the update errored: " .. tostring(result.error))
    runner.assert(result.added == 1, "the disabled radar was not announced")
    runner.assert(
      result.alert_message == "alert.nav-beacon-available-disabled",
      "the disabled radar used alert " .. tostring(result.alert_message)
    )
    runner.assert(
      math.abs(beacon.energy - energy_before) < 1e-6,
      "a radar with scanning disabled was charged for a scan"
    )

    helpers.funit_call("set_nav_beacon_enabled", unit_number, true)
  end)
end)

runner.test("nav beacon scan needs a full scan's energy", function()
  with_platform_radars(1, "funit-nav-energy", function(platforms, keys)
    local unit_number = keys[1]
    local beacon = helpers.storage().nav_beacons[unit_number]
    local cost = helpers.funit_call("get_nav_energy_cost", unit_number)

    beacon.energy = 0
    local result = helpers.funit_call("probe_nav_beacon_player", "nauvis")
    runner.assert(result.ok, "the update errored at zero energy: " .. tostring(result.error))
    runner.assert(result.added == 1, "the radar was not announced at zero energy")
    runner.assert(beacon.energy == 0, "a scan was charged without enough energy")

    beacon.energy = 3 * cost
    helpers.funit_call("probe_nav_beacon_player", "nauvis")
    runner.assert(
      math.abs(beacon.energy - 2 * cost) < 1e-6,
      "a scan with enough energy charged " .. tostring(3 * cost - beacon.energy)
        .. ", expected " .. tostring(cost)
    )
  end)
end)

runner.test("nav beacon update resets storage when the registered radar is invalid", function()
  -- The update tick reaches the reset branch when the recorded radar died without
  -- raising a destroy event (for example a deleted surface). It must rebuild the
  -- tracking data and must not also remove the player's alert.
  with_platform_radars(1, "funit-nav-invalid-update", function(platforms, keys)
    local unit_number = keys[1]
    local beacon = helpers.storage().nav_beacons[unit_number]
    runner.assert(beacon and beacon.valid, "the radar was not registered")
    beacon.destroy({ raise_destroy = false })
    runner.assert(not beacon.valid, "the radar is still valid after a silent destroy")
    runner.assert(
      helpers.storage().nav_surfaces[unit_number] ~= nil,
      "the nav surface was removed with the silent destroy; the test needs the stale pair"
    )

    local result = helpers.funit_call("probe_nav_beacon_player", "nauvis")
    runner.assert(result.ok, "the reset branch crashed: " .. tostring(result.error))
    runner.assert(
      helpers.storage().has_nav_beacons == false,
      "the update did not reset the invalid nav beacon storage"
    )
    runner.assert(result.removed == 0, "the reset branch also removed the player alert")
  end)
end)

runner.test("nav beacon update only visits players in remote view", function()
  -- The update tick used to loop over every player and remove the alert from
  -- each non-remote player on every interval. It now loops storage.nav_beacon_players,
  -- which is maintained from controller changes, and leaves remote view once.
  local storage = helpers.storage()
  runner.assert(type(storage.nav_beacon_players) == "table", "storage.nav_beacon_players is missing")

  local entered = helpers.funit_call(
    "probe_nav_beacon_controller_change",
    defines.controllers.character,
    defines.controllers.remote
  )
  runner.assert(entered.ok, "entering remote view errored: " .. tostring(entered.error))
  runner.assert(entered.tracked, "entering remote view did not track the player")
  runner.assert(entered.removed == 0, "entering remote view removed a beacon alert")

  local left = helpers.funit_call(
    "probe_nav_beacon_controller_change",
    defines.controllers.remote,
    defines.controllers.character
  )
  runner.assert(left.ok, "leaving remote view errored: " .. tostring(left.error))
  runner.assert(not left.tracked, "leaving remote view did not untrack the player")
  runner.assert(left.removed == 1, "leaving remote view did not remove the beacon alert exactly once")

  runner.assert(
    helpers.storage().nav_beacon_players[9999] == nil,
    "the probe player is still tracked after leaving remote view"
  )
end)

runner.test("player removal before nav beacon storage initialization does not crash", function()
  -- A save migration can remove players before on_configuration_changed has
  -- initialized storage.nav_beacon_players. Regression: on_player_removed
  -- indexed that table unconditionally and crashed the save load (#526). The
  -- remote probe clears the real storage table, invokes the registered event
  -- handler, and restores the table afterwards.
  local result = helpers.funit_call("probe_nav_beacon_player_removal", 9999)
  runner.assert(
    result.ok,
    "on_player_removed crashed without initialized nav beacon player storage: " .. tostring(result.error)
  )
end)
