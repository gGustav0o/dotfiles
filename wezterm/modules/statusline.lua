local wezterm = require 'wezterm'

local M = {}

local colors = {
  background = '#21182e',
  foreground = '#c9c2d3',
  accent = '#73f4e2',
  warning = '#f2c35b',
  critical = '#ff6b86',
}

local function append_segment(target, segment)
  if segment == nil then
    return
  end

  for _, item in ipairs(segment) do
    table.insert(target, item)
  end
end

local function render_text_segment(text, color)
  return {
    { Foreground = { Color = color or colors.foreground } },
    { Background = { Color = colors.background } },
    { Text = ' ' .. text .. ' ' },
  }
end

local function render_time_segment()
  return render_text_segment(wezterm.strftime('%H:%M'), colors.accent)
end

local function get_battery_percentage()
  if not wezterm.battery_info then
    return nil
  end

  local ok, batteries = pcall(wezterm.battery_info)

  if not ok or batteries == nil or #batteries == 0 then
    return nil
  end

  local charge = 0
  local count = 0

  for _, battery in ipairs(batteries) do
    if battery.state_of_charge ~= nil then
      charge = charge + battery.state_of_charge
      count = count + 1
    end
  end

  if count == 0 then
    return nil
  end

  local percentage = math.floor((charge / count) * 100 + 0.5)

  if percentage < 0 then
    return 0
  end

  if percentage > 100 then
    return 100
  end

  return percentage
end

local function render_battery_segment()
  local percentage = get_battery_percentage()

  if percentage == nil then
    return {}
  end

  local color = colors.foreground

  if percentage <= 20 then
    color = colors.critical
  elseif percentage <= 40 then
    color = colors.warning
  end

  return render_text_segment('BAT ' .. percentage .. '%', color)
end

function M.apply_to_config(config, dragon_pet)
  config.status_update_interval = 500

  wezterm.on('update-right-status', function(window, pane)
    local right_status = {}

    append_segment(right_status, render_time_segment())
    append_segment(right_status, render_battery_segment())

    if dragon_pet and dragon_pet.render_segment then
      append_segment(right_status, dragon_pet.render_segment(window, pane))
    end

    if #right_status == 0 then
      window:set_right_status('')
      return
    end

    window:set_right_status(wezterm.format(right_status))
  end)
end

return M