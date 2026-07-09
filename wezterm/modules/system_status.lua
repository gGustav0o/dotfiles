local wezterm = require 'wezterm'

local M = {}

local colors = {
  background = '#21182e',
  foreground = '#c9c2d3',
  accent = '#73f4e2',
  warning = '#f2c35b',
  critical = '#ff6b86',
}

local cpu_temperature_cache = {
  received_at = 0,
  value = nil,
  source = nil,
}

local cpu_temperature_stale_seconds = 120

local function render_text_segment(text, color)
  return {
    { Foreground = { Color = color or colors.foreground } },
    { Background = { Color = colors.background } },
    { Text = ' ' .. text .. ' ' },
  }
end

local function parse_temperature(value)
  local raw_value = tostring(value or ''):match('^%s*([-+]?%d+%.?%d*)')
  local value = tonumber(raw_value)

  if value == nil or value <= 0 or value >= 130 then
    return nil
  end

  return math.floor(value + 0.5)
end

local function get_cpu_temperature()
  local now = os.time()

  if cpu_temperature_cache.value == nil then
    return nil
  end

  if now - cpu_temperature_cache.received_at > cpu_temperature_stale_seconds then
    return nil
  end

  return cpu_temperature_cache.value
end

local function set_cpu_temperature_from_payload(value)
  local temperature = parse_temperature(value)

  if temperature == nil then
    cpu_temperature_cache.value = nil
    cpu_temperature_cache.received_at = 0
    cpu_temperature_cache.source = nil
    return
  end

  local source = tostring(value or ''):match('^[^|]+|[^|]*|([^|]+)')
  cpu_temperature_cache.value = temperature
  cpu_temperature_cache.received_at = os.time()
  cpu_temperature_cache.source = source
end

function M.apply_to_config(config)
  wezterm.on('user-var-changed', function(window, pane, name, value)
    if name ~= 'dotfiles_cpu_temperature' then
      return
    end

    set_cpu_temperature_from_payload(value)
  end)
end

function M.render_time_segment()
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

function M.render_battery_segment()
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

  return render_text_segment('電 ' .. percentage .. '%', color)
end

function M.render_cpu_temperature_segment()
  local temperature = get_cpu_temperature()

  if temperature == nil then
    return {}
  end

  local color = colors.foreground

  if temperature >= 90 then
    color = colors.critical
  elseif temperature >= 75 then
    color = colors.warning
  end

  return render_text_segment('熱 ' .. temperature .. 'C', color)
end

return M
