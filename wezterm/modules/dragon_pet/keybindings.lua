local wezterm = require 'wezterm'

local M = {}

local function send_key_action(key, mods)
  local send_key = { key = key }

  if mods ~= nil and mods ~= 'NONE' then
    send_key.mods = mods
  end

  return wezterm.action.SendKey(send_key)
end

local function react_and_send(state, key, mods, mode, ticks)
  return wezterm.action_callback(function(window, pane)
    state.set_mode(mode, ticks or 4)
    window:perform_action(send_key_action(key, mods), pane)
  end)
end

local function react_only(state, mode, ticks)
  return wezterm.action_callback(function(window, pane)
    state.set_mode(mode, ticks or 4)
  end)
end

local function add_send_key(config, state, key, mods, mode, ticks)
  local binding = {
    key = key,
    action = react_and_send(state, key, mods, mode, ticks),
  }

  if mods ~= nil then
    binding.mods = mods
  end

  table.insert(config.keys, binding)
end

local function add_pet_key(config, state, key, mods, mode, ticks)
  table.insert(config.keys, {
    key = key,
    mods = mods,
    action = react_only(state, mode, ticks),
  })
end

function M.apply_to_config(config, state)
  config.keys = config.keys or {}

  add_send_key(config, state, 'Enter', nil, 'jump', 5)
  add_send_key(config, state, 'Backspace', nil, 'angry', 5)
  add_send_key(config, state, 'Tab', nil, 'curious', 5)
  add_send_key(config, state, ' ', nil, 'typing', 4)

  add_send_key(config, state, 'c', 'CTRL', 'panic', 7)
  add_send_key(config, state, 'l', 'CTRL', 'sneeze', 6)
  add_send_key(config, state, 'r', 'CTRL', 'search', 5)
  add_send_key(config, state, 'u', 'CTRL', 'erase_line', 5)

  add_send_key(config, state, 'LeftArrow', nil, 'look_left', 3)
  add_send_key(config, state, 'RightArrow', nil, 'look_right', 3)
  add_send_key(config, state, 'UpArrow', nil, 'look_up', 3)
  add_send_key(config, state, 'DownArrow', nil, 'look_down', 3)

  add_pet_key(config, state, 'p', 'ALT', 'happy', 7)
  add_pet_key(config, state, 'f', 'ALT', 'eat', 8)
  add_pet_key(config, state, 'd', 'ALT', 'fire', 8)
end

return M
