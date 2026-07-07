local wezterm = require 'wezterm'

local M = {}

local path_separator = package.config:sub(1, 1)

local function normalize_separators(path)
  return (path:gsub('[\\/]+', path_separator))
end

function M.join(...)
  local parts = { ... }
  local path = ''

  for _, part in ipairs(parts) do
    if part ~= nil and part ~= '' then
      part = tostring(part)

      if path == '' then
        path = part
      else
        path = path:gsub('[\\/]+$', '') .. path_separator .. part:gsub('^[\\/]+', '')
      end
    end
  end

  return normalize_separators(path)
end

function M.dirname(path)
  local normalized = normalize_separators(path):gsub('[\\/]+$', '')
  local index = normalized:match('^.*()[\\/]')

  if index == nil then
    return '.'
  end

  return normalized:sub(1, index - 1)
end

M.wezterm = normalize_separators(wezterm.GLOBAL.dotfiles_wezterm_config_dir or wezterm.config_dir)
M.root = M.dirname(M.wezterm)
M.scripts = M.join(M.root, 'scripts')
M.media = M.join(M.root, 'media')
M.terminal_theme = M.join(M.media, 'terminal-themes', 'nagatoro_dark.png')
M.cpu_temperature_probe = M.join(M.scripts, 'runtime', 'get-cpu-temperature.ps1')

return M
