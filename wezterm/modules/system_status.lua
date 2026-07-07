local wezterm = require 'wezterm'

local paths = require 'modules.paths'

local M = {}

local colors = {
  background = '#21182e',
  foreground = '#c9c2d3',
  accent = '#73f4e2',
  warning = '#f2c35b',
  critical = '#ff6b86',
}

local cpu_temperature_cache = {
  checked_at = 0,
  value = nil,
}

local cpu_temperature_cache_seconds = 30

local function render_text_segment(text, color)
  return {
    { Foreground = { Color = color or colors.foreground } },
    { Background = { Color = colors.background } },
    { Text = ' ' .. text .. ' ' },
  }
end

local function parse_temperature(output)
  local raw_value = tostring(output or ''):match('[-+]?%d+%.?%d*')
  local value = tonumber(raw_value)

  if value == nil or value <= 0 or value >= 130 then
    return nil
  end

  return math.floor(value + 0.5)
end

local function run_child_process(command)
  if not wezterm.run_child_process then
    return nil
  end

  local ok, success, stdout = pcall(wezterm.run_child_process, command)

  if not ok or not success then
    return nil
  end

  return stdout
end

local function read_cpu_temperature()
  local commands = {
    { 'pwsh', '-NoLogo', '-NoProfile', '-NonInteractive', '-File', paths.cpu_temperature_probe },
    { 'powershell.exe', '-NoLogo', '-NoProfile', '-NonInteractive', '-File', paths.cpu_temperature_probe },
  }

  for _, command in ipairs(commands) do
    local value = parse_temperature(run_child_process(command))

    if value ~= nil then
      return value
    end
  end

  return nil
end

local function get_cpu_temperature()
  local now = os.time()

  if now - cpu_temperature_cache.checked_at < cpu_temperature_cache_seconds then
    return cpu_temperature_cache.value
  end

  cpu_temperature_cache.checked_at = now
  cpu_temperature_cache.value = read_cpu_temperature()

  return cpu_temperature_cache.value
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
