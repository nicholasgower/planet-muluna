-- Test-only remote interface used by the FUnit scenario.
--
-- This file is required only when the funit mod is active. It is inert in
-- normal play and exposes a few internal helpers that cannot be reached through
-- regular game events in a headless test.
local Public = {}

local function stage()
  return Muluna.funit
end

-- The test stub keeps the last stub root in this module so a test can build
-- the same player's GUI twice without returning function-bearing tables across
-- the remote interface boundary.
local last_build_entity_gui_root
local last_build_entity_gui_state

local function make_full_inventory_player(entity, player_position)
  local fake_inventory = {
    insert = function(_)
      return 0
    end,
  }
  local fake_player = {
    surface = entity.surface,
    position = player_position or entity.position,
    force = entity.force,
    get_inventory = function(_)
      return fake_inventory
    end,
    create_local_flying_text = function(_) end,
  }
  return fake_player
end

local function make_fake_game_for_player(real_game, player_index, fake_player)
  return setmetatable({ players = { [player_index] = fake_player } }, {
    __index = function(_, key)
      return real_game[key]
    end,
  })
end

remote.add_interface("muluna_funit", {
  get_storage = function()
    return storage
  end,

  set_technology_level = function(force_name, technology_name, level)
    return Muluna.set_technology_level(game.forces[force_name].technologies[technology_name], level)
  end,

  get_constants = function()
    return prototypes.mod_data["muluna-constants"].data
  end,

  get_telescope_data = function(unit_number)
    return storage.telescopes and storage.telescopes[unit_number]
  end,

  update_telescope = function(unit_number)
    local telescope = storage.telescopes and storage.telescopes[unit_number]
    if telescope then
      Muluna.update_telescope_daytime(telescope)
    end
  end,

  get_telescope_signals = function(unit_number)
    local telescope = storage.telescopes and storage.telescopes[unit_number]
    if not telescope then return nil end
    local combinator = telescope["constant-combinator"]
    if not combinator or not combinator.valid then return nil end
    return stage().get_telescope_combinator_signals(combinator.surface, combinator.force, telescope)
  end,

  get_telescope_combinator_stats = function()
    return stage().get_telescope_combinator_stats()
  end,

  set_telescope_asteroid_signals = function(unit_number, state)
    return stage().set_telescope_asteroid_signals(unit_number, state)
  end,

  get_telescope_probability = function(pollution, quality_level)
    return Muluna.get_telescope_probability(pollution, { level = quality_level or 0 })
  end,

  get_telescope_min_pollution = function(quality_level)
    return Muluna.get_telescope_min_pollution({ level = quality_level or 0 })
  end,

  get_telescope_max_pollution = function(quality_level)
    return Muluna.get_telescope_max_pollution({ level = quality_level or 0 })
  end,

  get_state_integer = function(state)
    return stage().get_state_integer(state)
  end,

  get_time_to_next_asteroid_check = function(unit_number)
    local telescope = storage.telescopes and storage.telescopes[unit_number]
    if not telescope then return nil end
    return stage().get_time_to_next_asteroid_check(telescope)
  end,

  short_update_roboport = function(unit_number)
    local entry = storage.burner_roboports and storage.burner_roboports[unit_number]
    local refueler = entry and entry.refueler
    if refueler and refueler.valid then
      stage().short_update_roboport(refueler)
    end
  end,

  set_cheat_mode = function(force_name)
    return stage().set_cheat_mode(game.forces[force_name or "player"])
  end,

  get_burner_roboport_data = function(unit_number)
    return storage.burner_roboports and storage.burner_roboports[unit_number]
  end,

  get_nav_scan_area = function(unit_number)
    local beacon = storage.nav_beacons and storage.nav_beacons[unit_number]
    if not beacon or not beacon.valid then return nil end
    return stage().get_nav_scan_area(beacon)
  end,

  set_nav_beacon_enabled = function(unit_number, enabled)
    local settings = storage.nav_beacons_other and storage.nav_beacons_other[unit_number]
    local beacon = storage.nav_beacons and storage.nav_beacons[unit_number]
    if not settings or not beacon or not beacon.valid then return false end
    settings.gui = settings.gui or {}
    settings.gui.enabled = enabled
    Muluna.update_nav_beacon_status(beacon)
    return true
  end,

  get_nav_energy_cost = function(unit_number)
    local beacon = storage.nav_beacons and storage.nav_beacons[unit_number]
    if not beacon or not beacon.valid then return nil end
    return stage().get_nav_energy_cost(beacon)
  end,

  get_nav_energy_cost_stats = function()
    return stage().get_nav_energy_cost_stats()
  end,

  reset_nav_energy_cost_cache = function()
    stage().reset_nav_energy_cost_cache()
  end,

  -- The update tick only reaches this branch through a player in remote view,
  -- which the headless FUnit scenario cannot create. Run the same per-player
  -- handler against a stub that records alert calls.
  -- Controller changes cannot be raised for a real player in the headless
  -- scenario. Drive the production tracking function with a stub that is only
  -- given a remove_alert method when the change actually removes the alert, so
  -- a function is never written into storage.
  probe_nav_beacon_controller_change = function(old_type, new_type)
    local removed = 0
    local stub = { controller_type = new_type }
    if new_type ~= defines.controllers.remote then
      function stub.remove_alert(_)
        removed = removed + 1
      end
    end
    local ok, err = pcall(stage().apply_controller_change, 9999, stub, old_type)
    return {
      ok = ok,
      error = err,
      removed = removed,
      tracked = storage.nav_beacon_players[9999] ~= nil,
    }
  end,

  -- A save migration can remove players before on_configuration_changed has
  -- initialized storage.nav_beacon_players. Clear the real table, invoke the
  -- registered on_player_removed handler, and restore the table so the test
  -- covers the exact event path without leaving storage behind.
  probe_nav_beacon_player_removal = function(player_index)
    local saved = storage.nav_beacon_players
    storage.nav_beacon_players = nil
    local handler = script.get_event_handler(defines.events.on_player_removed)
    local ok, err = pcall(handler, {
      name = defines.events.on_player_removed,
      tick = game.tick,
      player_index = player_index,
    })
    storage.nav_beacon_players = saved
    return { ok = ok, error = err }
  end,

  -- `script.get_event_handler` cannot retrieve the on_configuration_changed
  -- callback registered by finalize_events, so run the same on_init handler
  -- group that finalize_events wires to on_configuration_changed.
  probe_configuration_changed = function()
    local count = 0
    local ok, err = pcall(function()
      count = Muluna.events.funit_run_handlers(Muluna.events.events.on_init(), {
        name = "on_configuration_changed",
        tick = game.tick,
      })
    end)
    return { ok = ok, error = err, count = count }
  end,

  -- Player build events with a real player cannot be raised in the headless
  -- scenario. Invoke the registered on_built_entity handler with a stub player
  -- whose main inventory is deliberately full, so the refusal refund path sees
  -- insert() return 0.
  probe_telescope_refusal_with_full_inventory = function(entity, player_position)
    local handler = script.get_event_handler(defines.events.on_built_entity)
    if not handler then
      return { ok = false, error = "no on_built_entity handler is registered" }
    end
    local real_game = game
    local fake_player = make_full_inventory_player(entity, player_position)
    local fake_game = make_fake_game_for_player(real_game, 9999, fake_player)
    local previous_game = rawget(_G, "game")
    rawset(_G, "game", fake_game)
    local ok, err = pcall(handler, {
      name = defines.events.on_built_entity,
      tick = real_game.tick,
      player_index = 9999,
      entity = entity,
    })
    rawset(_G, "game", previous_game)
    return { ok = ok, error = err }
  end,

  -- Store an invalid beacon reference with a matching nav surface marker so a
  -- test can simulate stale storage from an earlier prototype version without
  -- running the recovery path.
  set_stale_nav_beacon = function(unit_number, probe)
    if probe and probe.valid then
      probe.destroy({ raise_destroy = false })
    end
    if not storage.nav_beacons then storage.nav_beacons = {} end
    if not storage.nav_surfaces then storage.nav_surfaces = {} end
    storage.nav_beacons[unit_number] = probe
    storage.nav_surfaces[unit_number] = prototypes.space_location["nauvis"]
    storage.has_nav_beacons = true
    return true
  end,

  probe_nav_beacon_player = function(surface_name, options)
    local surface
    for _, candidate in pairs(game.surfaces) do
      if candidate.name == surface_name then
        surface = candidate
        break
      end
    end
    if not surface then
      return { ok = false, error = "no surface named " .. tostring(surface_name) }
    end

    options = options or {}
    local calls = { added = 0, removed = 0 }
    local player = {
      surface = surface,
      force = game.forces[options.force or "player"],
      position = { x = 0, y = 0 },
      controller_type = defines.controllers.remote,
      mod_settings = { ["nav-beacon-display-alert"] = { value = options.display_alert ~= false } },
    }
    function player.add_custom_alert(entity, icon, message)
      calls.added = calls.added + 1
      calls.alert_entity = entity.unit_number
      calls.alert_message = message and message[1]
    end
    function player.remove_alert(_)
      calls.removed = calls.removed + 1
    end

    local ok, err = pcall(stage().update_player_nav_beacon, player)
    return {
      ok = ok,
      error = err,
      added = calls.added,
      removed = calls.removed,
      alert_entity = calls.alert_entity,
      alert_message = calls.alert_message,
    }
  end,

  -- The update tick only reaches this branch through a player in remote view,
  -- which the headless FUnit scenario cannot create. Invalidate the supplied
  -- probe entity, store it as the beacon, and call the same handler to exercise
  -- the stale-storage path.
  handle_invalid_nav_surface = function(unit_number, probe)
    if probe and probe.valid then
      probe.destroy({ raise_destroy = false })
    end
    if probe then
      storage.nav_beacons[unit_number] = probe
    end
    return stage().handle_invalid_nav_surface(unit_number)
  end,

  -- Player build events cannot be raised from script, so the FUnit suite calls
  -- the production build handler directly to exercise blueprint-tag handling.
  build_nav_beacon = function(entity, tags)
    stage().build_nav_beacon(entity, tags)
  end,

  get_heat_assembling_machine_data = function(unit_number)
    return storage.heat_assembling_machines and storage.heat_assembling_machines[unit_number]
  end,

  get_compound_blueprint_tags = function(unit_number)
    return stage().capture_compound_blueprint_tags(unit_number)
  end,

  get_compound_retry_state = function()
    return stage().get_compound_retry_state()
  end,

  -- The headless scenario cannot save and reload a map, so a test can apply the
  -- same state sync that on_load performs after a fresh control-stage load.
  apply_compound_load_state = function()
    return stage().apply_compound_load_state()
  end,

  -- Overturn one entry of a child index, or remove it when parent is nil, so a
  -- test can reproduce an older save (no index) or a stale index.
  set_compound_child_index = function(table_name, child_unit_number, parent_unit_number)
    local index = storage[table_name]
    if not index then
      if parent_unit_number == nil then return false end
      index = {}
      storage[table_name] = index
    end
    index[child_unit_number] = parent_unit_number
    return true
  end,

  -- Queue a wire whose other endpoint will never exist, so the retry timer
  -- starts and then drains a tick after it runs.
  queue_test_pending_wire = function(parent_unit_number)
    return stage().queue_test_pending_wire(parent_unit_number)
  end,

  transform_compound_offset = function(offset, direction, flip_horizontal, flip_vertical)
    return stage().transform_compound_offset(offset, direction, flip_horizontal, flip_vertical)
  end,

  get_walking_controller_branch = function(input_method)
    return stage().is_game_controller_input(input_method)
  end,

  -- The per-tick particle step needs a player, which the headless scenario has
  -- none of. Expose the direction averaging so its shape (and the fact that it
  -- copies the shared direction vector instead of mutating it) stays tested.
  get_walking_step_movement = function(direction_name, previous)
    return stage().get_walking_step_movement(direction_name, previous)
  end,

  -- The headless scenario has no player, so on_gui_opened/on_gui_click cannot
  -- be raised with a real GUI. Build the frame against a stub root that records
  -- each element definition and enforces the engine's checkbox state type.
  build_entity_gui = function(entity, selected, reuse_root)
    local function make_element(parent, state)
      local children = {}
      local element = { style = {}, children = children }
      element.add = function(definition)
        if definition.state ~= nil and type(definition.state) ~= "boolean" then
          error("GUI checkbox state must be a boolean, got " .. type(definition.state))
        end
        if definition.name and children[definition.name] then
          error("Gui element with name " .. definition.name .. " already present in the parent element.")
        end
        local child = make_element(element, state)
        local entry = {
          type = definition.type,
          name = definition.name,
          state = definition.state,
        }
        state.recorded[#state.recorded + 1] = { element = child, entry = entry }
        state.elements[#state.elements + 1] = entry
        if definition.name then
          children[definition.name] = child
          element[definition.name] = child
        end
        return child
      end
      element.destroy = function()
        local child_names = {}
        for child_name in pairs(children) do
          child_names[#child_names + 1] = child_name
        end
        for _, child_name in pairs(child_names) do
          children[child_name].destroy()
        end
        for i = #state.recorded, 1, -1 do
          if state.recorded[i].element == element then
            local entry = state.recorded[i].entry
            for j = #state.elements, 1, -1 do
              if state.elements[j] == entry then
                table.remove(state.elements, j)
              end
            end
            table.remove(state.recorded, i)
          end
        end
        if parent then
          for child_name, child in pairs(parent.children) do
            if child == element then
              parent.children[child_name] = nil
              if parent[child_name] == element then
                parent[child_name] = nil
              end
            end
          end
        end
      end
      return element
    end
    local root
    local state
    if reuse_root and last_build_entity_gui_root then
      root = last_build_entity_gui_root
      state = last_build_entity_gui_state
    else
      state = { recorded = {}, elements = {} }
      root = make_element(nil, state)
      last_build_entity_gui_root = root
      last_build_entity_gui_state = state
    end
    local ok, err = pcall(stage().build_entity_gui, { gui = { relative = root } }, entity, selected)
    return { ok = ok, error = err, elements = state.elements }
  end,

  handle_gui_click = function(element_name, opened)
    local player = { opened = opened }
    local ok, err = pcall(stage().handle_gui_click, player, { name = element_name })
    return { ok = ok, error = err, opened = player.opened }
  end,
})

return Public
