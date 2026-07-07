local wezterm = require 'wezterm'

local M = {}

local defaults = {
  enabled = true,
  idle_mode = 'sleep',
}

function M.init()
  if wezterm.GLOBAL.dragon_pet_enabled == nil then
    wezterm.GLOBAL.dragon_pet_enabled = defaults.enabled
  end

  if wezterm.GLOBAL.dragon_pet_idle_mode == nil then
    wezterm.GLOBAL.dragon_pet_idle_mode = defaults.idle_mode
  end
end

function M.is_enabled()
  return wezterm.GLOBAL.dragon_pet_enabled ~= false
end

function M.set_enabled(enabled)
  wezterm.GLOBAL.dragon_pet_enabled = enabled == true
end

function M.set_mode(mode, ticks)
  wezterm.GLOBAL.dragon_pet_mode = mode
  wezterm.GLOBAL.dragon_pet_ticks = ticks or 4
end

function M.get_mode()
  return wezterm.GLOBAL.dragon_pet_mode or M.get_idle_mode()
end

function M.set_idle_mode(mode)
  wezterm.GLOBAL.dragon_pet_idle_mode = mode or defaults.idle_mode
end

function M.get_idle_mode()
  return wezterm.GLOBAL.dragon_pet_idle_mode or defaults.idle_mode
end

function M.get_ticks()
  return wezterm.GLOBAL.dragon_pet_ticks or 0
end

function M.consume_tick()
  local ticks = M.get_ticks()

  if ticks <= 0 then
    local idle_mode = M.get_idle_mode()
    wezterm.GLOBAL.dragon_pet_mode = idle_mode
    return idle_mode
  end

  wezterm.GLOBAL.dragon_pet_ticks = ticks - 1
  return M.get_mode()
end

function M.next_frame_index(frame_count)
  wezterm.GLOBAL.dragon_pet_frame = (wezterm.GLOBAL.dragon_pet_frame or 0) + 1
  return ((wezterm.GLOBAL.dragon_pet_frame - 1) % frame_count) + 1
end

return M
