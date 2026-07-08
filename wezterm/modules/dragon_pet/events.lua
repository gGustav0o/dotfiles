local wezterm = require 'wezterm'

local M = {}

local event_modes = {
  success = 'success',
  failed = 'failed',
  long = 'long',
  pet_wake = 'wake',
  pet_happy = 'happy',
  pet_eat = 'eat',
  pet_fire = 'fire',
  pet_spark = 'spark',
  pet_panic = 'panic',
  git = 'guard',
  git_action = 'git_action',
  build_success = 'forge_success',
  build_failed = 'forge_failed',
  test_success = 'test_pass',
  test_failed = 'test_fail',
  cmake = 'forge',
  codex = 'summon',
  summon = 'summon',
  nano = 'scroll',
  scroll = 'scroll',
}

local event_ticks = {
  success = 6,
  failed = 9,
  long = 8,
  pet_wake = 5,
  pet_happy = 7,
  pet_eat = 8,
  pet_fire = 8,
  pet_spark = 6,
  pet_panic = 7,
  git = 6,
  git_action = 7,
  build_success = 8,
  build_failed = 10,
  test_success = 8,
  test_failed = 10,
  cmake = 8,
  codex = 8,
  summon = 8,
  nano = 6,
  scroll = 6,
}

local context_idle_modes = {
  default = 'sleep',
  git = 'guard',
  git_internals = 'forbidden',
  build = 'forge',
  test = 'test_idle',
  media = 'media',
}

local function first_payload_field(value)
  return value:match('^([^|]+)') or value
end

function M.register(state)
  wezterm.on('user-var-changed', function(window, pane, name, value)
    if name ~= 'dragon_pet_enabled' then
      return
    end

    local normalized = string.lower(value or '')

    if normalized == 'off' or normalized == 'false' or normalized == '0' then
      state.set_enabled(false)
      return
    end

    state.set_enabled(true)
    state.set_mode('wake', 4)
  end)

  wezterm.on('window-focus-changed', function(window, pane)
    if window:is_focused() then
      state.set_mode('wake', 5)
    else
      state.set_idle_mode('sleep_deep')
      state.set_mode('sleep_deep', 8)
    end
  end)

  wezterm.on('window-resized', function(window, pane)
    state.set_mode('dizzy', 6)
  end)

  wezterm.on('window-config-reloaded', function(window, pane)
    state.set_mode('reborn', 8)
  end)

  wezterm.on('bell', function(window, pane)
    state.set_mode('startled', 6)
  end)

  wezterm.on('user-var-changed', function(window, pane, name, value)
    if name == 'dragon_event' then
      local event = first_payload_field(value)
      state.set_mode(event_modes[event] or 'spark', event_ticks[event] or 6)
      return
    end

    if name == 'dragon_context' then
      local context = first_payload_field(value)
      local idle_mode = context_idle_modes[context] or context_idle_modes.default

      state.set_idle_mode(idle_mode)

      if state.get_ticks() <= 0 then
        state.set_mode(idle_mode, 0)
      end
    end
  end)
end

return M
